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

/// Decides what happens to the clicks of the whole system so that a click on
/// the Finder or on the Trash in the Dock opens BetterFinder instead of the
/// Finder, and that a right click can show BetterFinder's menu.
///
/// Such a click is kept from the Dock as a whole: the press, then the release,
/// wherever it happens. Like a button, it only counts when the mouse is still
/// on the same icon at the release. A menu opens at the press, as the Dock's
/// do. Every other click goes through.
public struct DockClick: Sendable {
    public enum Decision: Equatable, Sendable {
        /// The click goes on to where it was meant for.
        case pass
        /// The Dock never hears of it.
        case swallow
        /// Same, and BetterFinder is to answer for the icon.
        case swallowAndOpen(DockItem)
        /// Same, and BetterFinder is to show its menu on the icon.
        case swallowAndShowMenu(DockItem)
    }

    public enum Button: Sendable {
        case left
        case right
    }

    /// The icons whose clicks are taken; the others stay with the Dock.
    private let watched: Set<DockItem>

    /// The icons whose menu is replaced.
    private let menus: Set<DockItem>

    /// The icon pressed, until the release.
    private var pressed: DockItem?

    /// The button that opened a menu, until its release.
    private var menuButton: Button?

    public init(watching watched: Set<DockItem>, menus: Set<DockItem> = []) {
        self.watched = watched
        self.menus = menus
    }

    /// `hasModifiers`: a key such as Command is held; these clicks stay with
    /// the Dock. A click with Control asks for a menu: see `menuDown`. `item`, the icon under the
    /// mouse, is only asked when it matters: the answer costs a question to
    /// the Dock.
    public mutating func mouseDown(hasModifiers: Bool, item: () -> DockItem?) -> Decision {
        pressed = nil
        menuButton = nil
        guard !hasModifiers, let item = item(), watched.contains(item) else { return .pass }
        pressed = item
        return .swallow
    }

    public mutating func mouseUp(item: () -> DockItem?) -> Decision {
        guard let pressed else { return .pass }
        self.pressed = nil
        return item() == pressed ? .swallowAndOpen(pressed) : .swallow
    }

    /// A press that asks for a menu: the right button, or the left one with
    /// Control.
    public mutating func menuDown(_ button: Button, item: () -> DockItem?) -> Decision {
        pressed = nil
        menuButton = nil
        guard !menus.isEmpty, let item = item(), menus.contains(item) else { return .pass }
        menuButton = button
        return .swallowAndShowMenu(item)
    }

    /// The release of `button`, which the Dock must not hear of either when
    /// the press opened a menu.
    public mutating func menuUp(_ button: Button) -> Decision {
        guard menuButton == button else { return .pass }
        menuButton = nil
        return .swallow
    }

    /// Where the top left corner of a menu goes to sit beside `icon`, away
    /// from the edge of the screen the Dock is on. Coordinates have their
    /// origin at the bottom left, as windows do.
    public static func menuOrigin(size: CGSize, icon: CGRect, screen: CGRect, gap: CGFloat = 8) -> CGPoint {
        let toBottom = icon.minY - screen.minY
        let toLeft = icon.minX - screen.minX
        let toRight = screen.maxX - icon.maxX
        var origin = if toBottom <= min(toLeft, toRight) {
            CGPoint(x: icon.midX - size.width / 2, y: icon.maxY + gap + size.height)
        } else if toLeft < toRight {
            CGPoint(x: icon.maxX + gap, y: icon.midY + size.height / 2)
        } else {
            CGPoint(x: icon.minX - gap - size.width, y: icon.midY + size.height / 2)
        }
        origin.x = max(screen.minX, min(origin.x, screen.maxX - size.width))
        origin.y = min(screen.maxY, max(origin.y, screen.minY + size.height))
        return origin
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
