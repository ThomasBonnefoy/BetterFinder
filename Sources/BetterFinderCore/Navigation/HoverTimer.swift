import Foundation

/// Tells when something has been held over the same target long enough:
/// a dragged file over a tab, which then opens, like a folder does in the
/// Finder ("spring loading").
public struct HoverTimer<Target: Hashable>: Sendable where Target: Sendable {
    /// How long the target must be held.
    public let delay: TimeInterval

    private var target: Target?
    private var since = Date.distantPast
    private var fired = false

    public init(delay: TimeInterval = 0.7) {
        self.delay = delay
    }

    /// Reports what is under the pointer now (`nil` for nothing). Answers
    /// `true`, once, when the same target has been there for the whole delay.
    public mutating func update(_ current: Target?, at now: Date = Date()) -> Bool {
        guard let current else {
            reset()
            return false
        }
        if current != target {
            target = current
            since = now
            fired = false
            return false
        }
        guard !fired, now.timeIntervalSince(since) >= delay else { return false }
        fired = true
        return true
    }

    public mutating func reset() {
        target = nil
        fired = false
    }
}
