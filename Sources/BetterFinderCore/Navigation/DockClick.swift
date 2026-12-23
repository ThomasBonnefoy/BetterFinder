import CoreGraphics
import Foundation

/// The icons of the Dock that belong to the Finder, and that BetterFinder can
/// answer for.
public enum DockItem: CaseIterable, Sendable {
    case finder
    case trash

    /// Recognizes an icon from what the Dock says of it through the
    /// accessibility API: its subrole, and the app it stands for. Nil for any
    /// other icon, minimized Finder windows included.
    public init?(subrole: String?, url: URL?) {
        switch subrole {
        case "AXTrashDockItem":
            self = .trash
        case "AXApplicationDockItem" where url?.path(percentEncoded: false).trimmingSuffix("/") == Self.finderPath:
            self = .finder
        default:
            return nil
        }
    }

    private static let finderPath = "/System/Library/CoreServices/Finder.app"
}

private extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}

/// Decides what happens to the left clicks of the whole system so that a click
/// on the Finder or on the Trash in the Dock opens BetterFinder instead of the
/// Finder.
///
/// Such a click is kept from the Dock as a whole: the press, then the release,
/// wherever it happens. Like a button, it only counts when the mouse is still
/// on the same icon at the release. Every other click goes through.
public struct DockClick: Sendable {
    public enum Decision: Equatable, Sendable {
        /// The click goes on to where it was meant for.
        case pass
        /// The Dock never hears of it.
        case swallow
        /// Same, and BetterFinder is to answer for the icon.
        case swallowAndOpen(DockItem)
    }

    /// The icons whose clicks are taken; the others stay with the Dock.
    private let watched: Set<DockItem>

    /// The icon pressed, until the release.
    private var pressed: DockItem?

    public init(watching watched: Set<DockItem>) {
        self.watched = watched
    }

    /// `hasModifiers`: a key such as Control (a right click) or Command is
    /// held; these clicks stay with the Dock. `item`, the icon under the
    /// mouse, is only asked when it matters: the answer costs a question to
    /// the Dock.
    public mutating func mouseDown(hasModifiers: Bool, item: () -> DockItem?) -> Decision {
        pressed = nil
        guard !hasModifiers, let item = item(), watched.contains(item) else { return .pass }
        pressed = item
        return .swallow
    }

    public mutating func mouseUp(item: () -> DockItem?) -> Decision {
        guard let pressed else { return .pass }
        self.pressed = nil
        return item() == pressed ? .swallowAndOpen(pressed) : .swallow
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
