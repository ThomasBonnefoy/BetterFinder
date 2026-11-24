import Foundation

/// Which way a swipe sends the user in the history.
public enum SwipeDirection: Equatable, Sendable {
    case back
    case forward
}

/// Turns the horizontal motion of a two-finger trackpad gesture into a
/// "back" or "forward", like Chrome and Safari do.
///
/// Feed it the distance the fingers moved, in points and as the fingers
/// see it: positive when they move to the right. Moving right brings back the
/// page that was on the left, so it means "back".
public struct SwipeRecognizer: Sendable {
    /// Distance the fingers must travel sideways before the swipe counts.
    public var threshold: Double
    /// How much further sideways than up and down the fingers must go.
    public var dominance: Double

    private var horizontal = 0.0
    private var vertical = 0.0
    private var finished = false

    public init(threshold: Double = 100, dominance: Double = 2) {
        self.threshold = threshold
        self.dominance = dominance
    }

    /// The fingers touched the trackpad: a new gesture starts.
    public mutating func begin() {
        horizontal = 0
        vertical = 0
        finished = false
    }

    /// The fingers moved. Answers once per gesture, as soon as the swipe is
    /// clear: far enough, and more sideways than vertical.
    public mutating func add(dx: Double, dy: Double) -> SwipeDirection? {
        guard !finished else { return nil }
        horizontal += dx
        vertical += dy
        // A gesture that has gone mostly up or down is a scroll: leave it be.
        if abs(vertical) > threshold / 2, abs(vertical) * dominance > abs(horizontal) {
            finished = true
            return nil
        }
        guard abs(horizontal) >= threshold, abs(horizontal) >= abs(vertical) * dominance else { return nil }
        finished = true
        return horizontal > 0 ? .back : .forward
    }

    /// The fingers left the trackpad.
    public mutating func end() {
        finished = true
    }
}
