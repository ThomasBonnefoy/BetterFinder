import Foundation

/// Which way a swipe sends the user in the history.
public enum SwipeDirection: Equatable, Sendable {
    case back
    case forward
}

/// Follows a two-finger trackpad gesture sideways and tells whether it is a
/// "back" or a "forward", like Chrome and Safari do: the page follows the
/// fingers, and the swipe counts when they lift far enough to the side.
///
/// Feed it the distance the fingers moved, in points and as the fingers
/// see it: positive when they move to the right. Moving right brings back the
/// page that was on the left, so it means "back".
public struct SwipeRecognizer: Sendable {
    /// Distance the fingers must travel sideways for the swipe to count.
    public var threshold: Double
    /// How much further sideways than up and down the fingers must go.
    public var dominance: Double

    private var horizontal = 0.0
    private var vertical = 0.0
    /// Between `begin()` and `end()`.
    private var tracking = false
    /// The gesture went up or down: it is a scroll, not a swipe.
    private var rejected = false

    public init(threshold: Double = 100, dominance: Double = 2) {
        self.threshold = threshold
        self.dominance = dominance
    }

    /// The fingers touched the trackpad: a new gesture starts.
    public mutating func begin() {
        horizontal = 0
        vertical = 0
        tracking = true
        rejected = false
    }

    /// The fingers moved.
    public mutating func add(dx: Double, dy: Double) {
        guard tracking, !rejected else { return }
        horizontal += dx
        vertical += dy
        // A gesture that has gone mostly up or down is a scroll: leave it be,
        // even if it turns sideways afterwards.
        if abs(vertical) > threshold / 2, abs(vertical) * dominance > abs(horizontal) {
            rejected = true
        }
    }

    /// How far the fingers went sideways, in points (positive to the right),
    /// for the page to follow them. 0 for a scroll or outside a gesture.
    public var distance: Double {
        guard tracking, !rejected, abs(horizontal) > abs(vertical) else { return 0 }
        return horizontal
    }

    /// How far the swipe has gone, from -1 to 1: 1 when it is far enough to
    /// go back, -1 to go forward.
    public var progress: Double {
        max(-1, min(1, distance / threshold))
    }

    /// Where the swipe would go if the fingers lifted now: far enough, and
    /// clearly more sideways than vertical. Going back toward the start
    /// before lifting cancels it.
    public var armed: SwipeDirection? {
        let distance = distance
        guard abs(distance) >= threshold, abs(distance) >= abs(vertical) * dominance else { return nil }
        return distance > 0 ? .back : .forward
    }

    /// The fingers left the trackpad: answers where to go, if anywhere.
    @discardableResult
    public mutating func end() -> SwipeDirection? {
        defer { tracking = false }
        return armed
    }
}
