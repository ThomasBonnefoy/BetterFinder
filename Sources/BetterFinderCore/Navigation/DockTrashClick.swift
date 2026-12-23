import CoreGraphics

/// Decides what happens to the left clicks of the whole system so that a click
/// on the Trash in the Dock opens BetterFinder instead of the Finder.
///
/// A click on the Trash is kept from the Dock as a whole: the press, then the
/// release, wherever it happens. Like a button, it only counts when the mouse
/// is still on the Trash at the release. Every other click goes through.
public struct DockTrashClick: Sendable {
    public enum Decision: Equatable, Sendable {
        /// The click goes on to where it was meant for.
        case pass
        /// The Dock never hears of it.
        case swallow
        /// Same, and the Trash is to be shown.
        case swallowAndOpen
    }

    /// True between the press on the Trash and the release.
    private var isPressed = false

    public init() {}

    /// `hasModifiers`: a key such as Control (a right click) or Command is
    /// held; these clicks stay with the Dock. `isOnTrash` is only asked when
    /// it matters: the answer costs a question to the Dock.
    public mutating func mouseDown(hasModifiers: Bool, isOnTrash: () -> Bool) -> Decision {
        isPressed = !hasModifiers && isOnTrash()
        return isPressed ? .swallow : .pass
    }

    public mutating func mouseUp(isOnTrash: () -> Bool) -> Decision {
        guard isPressed else { return .pass }
        isPressed = false
        return isOnTrash() ? .swallowAndOpen : .swallow
    }

    /// How far from the edge of a screen the Dock can reach, with the largest
    /// icons and the magnification.
    public static let dockReach: CGFloat = 200

    /// True when the Dock may be under `point`: near the left, right or bottom
    /// edge of a screen. Spares the Dock a question for most clicks.
    /// Coordinates have their origin at the top left, as events do.
    public static func mayBeOnDock(_ point: CGPoint, screens: [CGRect]) -> Bool {
        guard let screen = screens.first(where: { $0.contains(point) }) else { return false }
        return point.x - screen.minX < dockReach
            || screen.maxX - point.x < dockReach
            || screen.maxY - point.y < dockReach
    }
}
