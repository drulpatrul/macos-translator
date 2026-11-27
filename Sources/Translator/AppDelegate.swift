import AppKit
import ApplicationServices
import TranslatorCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let statusMenu = NSMenu()
    private let detector = DoubleCopyDetector(threshold: 0.4)
    private let translateService = GoogleTranslateService()
    private let popupController = TranslationPopupController()

    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var translationTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMenuBar()
        requestAccessibilityIfNeeded()
        startKeyMonitoring()
    }

    func applicationWillTerminate(_ notification: Notification) {
        translationTask?.cancel()
        if let monitor = globalKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(
                systemSymbolName: "character.bubble",
                accessibilityDescription: "Translator"
            )
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Translator (Cmd + двойное C)"
        }

        statusMenu.delegate = self
        statusItem.menu = statusMenu
        rebuildMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        statusMenu.removeAllItems()

        if AXIsProcessTrusted() {
            let readyItem = NSMenuItem(title: "Готово: Cmd + двойное C", action: nil, keyEquivalent: "")
            readyItem.isEnabled = false
            statusMenu.addItem(readyItem)
        } else {
            let grantItem = NSMenuItem(
                title: "Выдать доступ (Универсальный доступ)...",
                action: #selector(openAccessibilitySettings),
                keyEquivalent: ""
            )
            grantItem.target = self
            statusMenu.addItem(grantItem)
        }

        statusMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Выход",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        statusMenu.addItem(quitItem)
    }

    private func requestAccessibilityIfNeeded() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Global Cmd + Double C Monitoring

    private func startKeyMonitoring() {
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.processKeyEvent(event)
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.processKeyEvent(event)
            return event
        }
    }

    private func processKeyEvent(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isCommandOnly = modifiers == .command

        let triggered = detector.handleKeyDown(
            keyCode: event.keyCode,
            isCommandOnly: isCommandOnly,
            isRepeat: event.isARepeat,
            timestamp: event.timestamp
        )

        if triggered {
            triggerTranslation()
        }
    }

    private func triggerTranslation() {
        let anchorPoint = NSEvent.mouseLocation
        translationTask?.cancel()

        translationTask = Task { [weak self] in
            // Allow the frontmost application a brief moment to finish writing to NSPasteboard.
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard !Task.isCancelled, let self else { return }

            guard let rawText = NSPasteboard.general.string(forType: .string) else {
                return
            }
            let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                return
            }

            self.popupController.showLoading(near: anchorPoint)

            do {
                let translated = try await self.translateService.translate(text, to: "ru")
                guard !Task.isCancelled else { return }
                self.popupController.showTranslation(translated, near: anchorPoint)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.popupController.showError(error.localizedDescription, near: anchorPoint)
            }
        }
    }
}
