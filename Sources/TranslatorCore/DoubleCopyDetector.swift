import Foundation

/// Detects two consecutive Cmd+C presses within a short time window.
public final class DoubleCopyDetector {
    /// Physical ANSI keyCode for the 'C' key (layout-independent).
    public static let cKeyCode: UInt16 = 8

    public let threshold: TimeInterval
    private var lastCopyTimestamp: TimeInterval?

    public init(threshold: TimeInterval = 0.4) {
        self.threshold = threshold
    }

    /// Processes a keyDown event and returns `true` when Cmd + double C is detected.
    @discardableResult
    public func handleKeyDown(
        keyCode: UInt16,
        isCommandOnly: Bool,
        isRepeat: Bool,
        timestamp: TimeInterval
    ) -> Bool {
        if isRepeat {
            return false
        }

        guard keyCode == Self.cKeyCode, isCommandOnly else {
            lastCopyTimestamp = nil
            return false
        }

        if let last = lastCopyTimestamp,
           timestamp >= last,
           (timestamp - last) <= threshold {
            lastCopyTimestamp = nil
            return true
        }

        lastCopyTimestamp = timestamp
        return false
    }

    public func reset() {
        lastCopyTimestamp = nil
    }
}
