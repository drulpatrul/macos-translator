import AppKit
import SwiftUI

private final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class TranslationPopupController {
    private let state = TranslationPopupState()
    private let panel: FloatingPanel
    private let hostingView: NSHostingView<TranslationPopupView>

    private var globalDismissMouseMonitor: Any?
    private var localDismissMouseMonitor: Any?
    private var globalDismissKeyMonitor: Any?
    private var localDismissKeyMonitor: Any?

    private let minWidth: CGFloat = 140
    private let maxWidth: CGFloat = 420
    private let minHeight: CGFloat = 40
    private let maxHeight: CGFloat = 360

    init() {
        let view = TranslationPopupView(state: state)
        self.hostingView = NSHostingView(rootView: view)

        self.panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 160, height: 44),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = hostingView
    }

    func showLoading(near anchor: NSPoint) {
        state.content = .loading
        present(withSize: NSSize(width: 148, height: 42), near: anchor)
    }

    func showTranslation(_ text: String, near anchor: NSPoint) {
        state.content = .translated(text)
        let size = calculateSize(for: text, font: .systemFont(ofSize: 14), horizontalPadding: 28, verticalPadding: 24)
        present(withSize: size, near: anchor)
    }

    func showError(_ message: String, near anchor: NSPoint) {
        state.content = .error(message)
        let size = calculateSize(for: message, font: .systemFont(ofSize: 13), horizontalPadding: 28, verticalPadding: 20)
        present(withSize: size, near: anchor)
    }

    func hide() {
        removeDismissMonitors()
        panel.orderOut(nil)
    }

    private func present(withSize size: NSSize, near anchor: NSPoint) {
        let origin = clampedOrigin(for: size, near: anchor)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
        installDismissMonitors()
    }

    private func calculateSize(
        for text: String,
        font: NSFont,
        horizontalPadding: CGFloat,
        verticalPadding: CGFloat
    ) -> NSSize {
        let maxTextWidth = maxWidth - horizontalPadding
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let bounding = (text as NSString).boundingRect(
            with: NSSize(width: maxTextWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes
        )

        let width = min(maxWidth, max(minWidth, ceil(bounding.width) + horizontalPadding + 6))
        let height = min(maxHeight, max(minHeight, ceil(bounding.height) + verticalPadding + 6))
        return NSSize(width: width, height: height)
    }

    private func clampedOrigin(for size: NSSize, near anchor: NSPoint) -> NSPoint {
        let screen = NSScreen.screens.first { NSMouseInRect(anchor, $0.frame, false) } ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 12
        let cursorOffset: CGFloat = 16

        // Default: slightly below and to the right of the cursor.
        var x = anchor.x + cursorOffset
        var y = anchor.y - size.height - cursorOffset

        if x + size.width + margin > visibleFrame.maxX {
            x = visibleFrame.maxX - size.width - margin
        }
        if x < visibleFrame.minX + margin {
            x = visibleFrame.minX + margin
        }

        if y < visibleFrame.minY + margin {
            // Flip above the cursor if there isn't enough room below.
            y = anchor.y + cursorOffset
        }
        if y + size.height + margin > visibleFrame.maxY {
            y = visibleFrame.maxY - size.height - margin
        }

        return NSPoint(x: x, y: y)
    }

    // MARK: - Dismiss Monitors

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalDismissMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.panel.isVisible else { return }
                let clickLocation = NSEvent.mouseLocation
                if !self.panel.frame.contains(clickLocation) {
                    self.hide()
                }
            }
        }

        localDismissMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, self.panel.isVisible else { return event }
            let clickLocation = NSEvent.mouseLocation
            if !self.panel.frame.contains(clickLocation) {
                self.hide()
            }
            return event
        }

        globalDismissKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                Task { @MainActor in
                    self?.hide()
                }
            }
        }

        localDismissKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.hide()
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let m = globalDismissMouseMonitor { NSEvent.removeMonitor(m); globalDismissMouseMonitor = nil }
        if let m = localDismissMouseMonitor { NSEvent.removeMonitor(m); localDismissMouseMonitor = nil }
        if let m = globalDismissKeyMonitor { NSEvent.removeMonitor(m); globalDismissKeyMonitor = nil }
        if let m = localDismissKeyMonitor { NSEvent.removeMonitor(m); localDismissKeyMonitor = nil }
    }
}
