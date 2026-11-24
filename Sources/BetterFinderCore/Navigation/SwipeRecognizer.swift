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
    /// The gesture went up or down: it is a scroll.
    private var rejected = false
    /// Where the swipe went far enough, waiting for the fingers to lift.
    private var armed: SwipeDirection?

    public init(threshold: Double = 100, dominance: Double = 2) {
        self.threshold = threshold
        self.dominance = dominance
    }

    /// The fingers touched the trackpad: a new gesture starts.
    public mutating func begin() {
        horizontal = 0
        vertical = 0
        finished = false
        rejected = false
        armed = nil
    }

    /// How far the swipe has gone, from -1 to 1: 1 when it is far enough to
    /// go back, -1 to go forward, 0 when the fingers have not moved sideways
    /// or the gesture is a scroll. For showing the swipe while it happens.
    public var progress: Double {
        guard !rejected, abs(horizontal) > abs(vertical) else { return 0 }
        return max(-1, min(1, horizontal / threshold))
    }

    /// The fingers moved. Answers once per gesture, as soon as the swipe is
    /// clear: far enough, and more sideways than vertical. The swipe is then
    /// "armed": it counts when the fingers lift (`end()`).
    public mutating func add(dx: Double, dy: Double) -> SwipeDirection? {
        guard !finished else { return nil }
        horizontal += dx
        vertical += dy
        // A gesture that has gone mostly up or down is a scroll: leave it be.
        if abs(vertical) > threshold / 2, abs(vertical) * dominance > abs(horizontal) {
            finished = true
            rejected = true
            return nil
        }
        guard abs(horizontal) >= threshold, abs(horizontal) >= abs(vertical) * dominance else { return nil }
        finished = true
        armed = horizontal > 0 ? .back : .forward
        return armed
    }

    /// The fingers left the trackpad. Answers the direction when the swipe
    /// went far enough, like Chrome, which goes when the fingers lift.
    @discardableResult
    public mutating func end() -> SwipeDirection? {
        defer {
            finished = true
            armed = nil
        }
        return armed
    }
}
