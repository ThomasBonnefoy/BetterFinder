import CoreGraphics

/// Where the titles of a menu bar go, as macOS places them: one after the
/// other from the Apple menu on, and past the notch when they reach it.
/// Everything is measured from the left edge of the screen.
public struct MenuBarLayout: Equatable, Sendable {
    /// Where the first title starts, right after the Apple menu.
    public static let start: CGFloat = 43
    /// What macOS leaves between the notch and the first title after it.
    static let notchGap: CGFloat = 9

    public struct Title: Equatable, Sendable {
        public let x: CGFloat
        public let width: CGFloat
        public var maxX: CGFloat { x + width }
    }

    public let titles: [Title]
    /// Where the bar has to end to hold its titles and to hide the ones
    /// macOS shows below it.
    public let end: CGFloat

    /// `hiding`: the widths of the titles below, which belong to another app.
    public init(widths: [CGFloat], hiding others: [CGFloat] = [], notch: ClosedRange<CGFloat>? = nil) {
        titles = Self.place(widths, notch: notch)
        let hidden = Self.place(others, notch: notch)
        // Up to the notch at least: the end of the bar does not show there.
        end = [titles.last?.maxX, hidden.last?.maxX, notch?.lowerBound].compactMap(\.self).max() ?? Self.start
    }

    private static func place(_ widths: [CGFloat], notch: ClosedRange<CGFloat>?) -> [Title] {
        var x = start
        return widths.map { width in
            if let notch, x < notch.upperBound, x + width > notch.lowerBound {
                x = notch.upperBound + notchGap
            }
            defer { x += width }
            return Title(x: x, width: width)
        }
    }

    public func title(at x: CGFloat) -> Int? {
        titles.firstIndex { $0.x <= x && x < $0.maxX }
    }
}

/// Decides when the open menu of a menu bar gives way to another one: the
/// mouse slides onto another title, or an arrow key leaves the menu.
///
/// To be told of the mouse and the keys again and again while a menu is open.
public struct MenuBarTracking: Sendable {
    public enum Arrow: Sendable {
        case left
        case right
    }

    /// What is highlighted in the open menu.
    public enum Highlight: Sendable {
        /// Nothing, or an item without a submenu.
        case item
        /// An item with a submenu, which the right arrow goes into.
        case submenuItem
        /// An item inside a submenu, which the left arrow comes out of.
        case itemInSubmenu
        /// Inside a submenu, an item that has one too.
        case submenuItemInSubmenu

        fileprivate var isInSubmenu: Bool { self == .itemInSubmenu || self == .submenuItemInSubmenu }
    }

    private var hovered: Int?
    private var arrow: Arrow?
    private var highlight = Highlight.item
    /// The left arrow closed the submenu: macOS still tells of the item that
    /// was highlighted in it.
    private var isSubmenuClosed = false

    /// `hovered` and `arrow`: what is already so when the first menu opens.
    public init(hovered: Int?, arrow: Arrow? = nil) {
        self.hovered = hovered
        self.arrow = arrow
    }

    /// The menu to open instead of `open`, among `count`. Nil to change nothing.
    public mutating func next(
        from open: Int, count: Int, hovered: Int?, arrow: Arrow?, highlight: Highlight
    ) -> Int? {
        // The menu may have answered the key already: what was highlighted
        // before it says whether the key was for a submenu.
        let before = self.highlight
        let isNewKey = arrow != self.arrow
        // The mouse only counts when it moves to a title: with the arrows,
        // the menu goes away from under it.
        let isNewTitle = hovered != self.hovered
        self.hovered = hovered
        self.arrow = arrow
        if !highlight.isInSubmenu { isSubmenuClosed = false }
        self.highlight = isSubmenuClosed ? .submenuItem : highlight

        if isNewKey, let arrow {
            switch (arrow, before) {
            case (.right, .item), (.right, .itemInSubmenu): return moved(to: (open + 1) % count)
            case (.left, .item), (.left, .submenuItem): return moved(to: (open + count - 1) % count)
            case (.left, .itemInSubmenu), (.left, .submenuItemInSubmenu):
                isSubmenuClosed = true
                self.highlight = .submenuItem
                return nil
            case (.right, .submenuItem), (.right, .submenuItemInSubmenu):
                isSubmenuClosed = false
                return nil
            }
        }
        if isNewTitle, let hovered, hovered != open { return moved(to: hovered) }
        return nil
    }

    /// Nothing is highlighted in a menu that just opened.
    private mutating func moved(to index: Int) -> Int {
        highlight = .item
        isSubmenuClosed = false
        return index
    }
}
