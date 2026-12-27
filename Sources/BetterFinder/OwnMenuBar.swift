import AppKit
import BetterFinderCore

/// The menu bar of BetterFinder when it has no icon in the Dock.
///
/// macOS only gives a menu bar to apps that have an icon: without one, the
/// menus of the app that was there before stay at the top of the screen. So
/// BetterFinder lays its own titles over them while it is in front, with the
/// very menus the real menu bar would have. The Apple menu and the icons on
/// the right stay macOS's.
@MainActor
final class OwnMenuBar {
    static let shared = OwnMenuBar()

    /// Whether one of the menus is open, or doing what was chosen in it.
    private(set) var isChoosing = false

    private var panels: [MenuBarPanel] = []
    /// The titles macOS shows below, those of the app that was in front.
    private var otherWidths: [CGFloat] = []
    private var observations: [NSKeyValueObservation] = []

    private init() {}

    /// Follows what changes the bar, once for the whole app.
    func start() {
        let center = NotificationCenter.default
        for name in [
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification,
            NSApplication.didChangeScreenParametersNotification,
        ] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    OwnMenuBar.shared.update()
                    OwnMenuBar.shared.measureOtherMenus()
                }
            }
        }
        // SwiftUI may add or remove menus at any time.
        for name in [
            NSMenu.didAddItemNotification,
            NSMenu.didRemoveItemNotification,
            NSMenu.didChangeItemNotification,
        ] {
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                let menu = (note.object as? NSMenu).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let main = NSApp.mainMenu, menu == ObjectIdentifier(main) else { return }
                    OwnMenuBar.shared.update()
                }
            }
        }
        observations = [
            NSWorkspace.shared.observe(\.menuBarOwningApplication) { _, _ in
                DispatchQueue.main.async { OwnMenuBar.shared.measureOtherMenus() }
            },
        ]
        update()
    }

    private var isNeeded: Bool { DockClicks.shared.hidesOwnIcon && NSApp.isActive && !hidesByItself }

    /// "Automatically hide and show the menu bar" in the settings of macOS:
    /// nothing tells when it shows, and BetterFinder's would stay over the
    /// windows. The titles are then those of the app that was there before.
    private var hidesByItself: Bool { UserDefaults.standard.bool(forKey: "_HIHideMenuBar") }

    func update() {
        guard isNeeded else {
            for panel in panels { panel.orderOut(nil) }
            return
        }
        // Rebuilt under an open menu, the title would lose its highlight.
        guard !isChoosing else { return }
        let screens = NSScreen.screensHaveSeparateSpaces ? NSScreen.screens : Array(NSScreen.screens.prefix(1))
        while panels.count > screens.count { panels.removeLast().orderOut(nil) }
        while panels.count < screens.count { panels.append(MenuBarPanel()) }
        for (panel, screen) in zip(panels, screens) {
            panel.show(Self.titles, hiding: otherWidths, on: screen)
        }
    }

    /// The menus of the real menu bar, which exist even when it is not shown.
    private static var titles: [(text: String, menu: NSMenu)] {
        (NSApp.mainMenu?.items ?? []).filter { !$0.isHidden }.enumerated().compactMap { index, item in
            // The first one is named after the app, whatever its title.
            item.submenu.map { (index == 0 ? "BetterFinder" : item.title, $0) }
        }
    }

    // MARK: - The menus below

    private func measureOtherMenus() {
        guard isNeeded, let other = NSWorkspace.shared.menuBarOwningApplication, other != .current
        else { return }
        let pid = other.processIdentifier
        // Not here: the other app may be slow to answer.
        DispatchQueue.global(qos: .userInteractive).async {
            let widths = MenuBarProbe.titleWidths(of: pid)
            DispatchQueue.main.async {
                guard NSWorkspace.shared.menuBarOwningApplication?.processIdentifier == pid,
                      OwnMenuBar.shared.otherWidths != widths
                else { return }
                OwnMenuBar.shared.otherWidths = widths
                OwnMenuBar.shared.update()
            }
        }
    }

    // MARK: - Opening

    /// Opens the menu of `index`, then the ones the mouse or the arrows go to,
    /// until one is chosen from or closed.
    fileprivate func open(_ index: Int, in bar: MenuBarView) {
        guard !isChoosing else { return }
        isChoosing = true
        defer {
            isChoosing = false
            update()
        }
        var tracking = MenuBarTracking(hovered: bar.titleUnderMouse, arrow: Self.arrow)
        var current: Int? = index
        while let open = current, bar.titles.indices.contains(open) {
            current = nil
            // No event comes here while a menu is open: look instead.
            let timer = Timer(timeInterval: 1 / 60, repeats: true) { _ in
                MainActor.assumeIsolated {
                    let menu = bar.titles[open].menu
                    guard current == nil, let next = tracking.next(
                        from: open, count: bar.titles.count, hovered: bar.titleUnderMouse,
                        arrow: Self.arrow, highlight: Self.highlight(in: menu))
                    else { return }
                    current = next
                    menu.cancelTrackingWithoutAnimation()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            bar.lit = open
            bar.titles[open].menu.popUp(positioning: nil, at: bar.menuOrigin(of: open), in: bar)
            timer.invalidate()
            bar.lit = nil
        }
    }

    private static var arrow: MenuBarTracking.Arrow? {
        if CGEventSource.keyState(.combinedSessionState, key: 123) { return .left }
        if CGEventSource.keyState(.combinedSessionState, key: 124) { return .right }
        return nil
    }

    private static func highlight(in menu: NSMenu) -> MenuBarTracking.Highlight {
        guard let submenu = menu.highlightedItem?.submenu else { return .item }
        guard var item = submenu.highlightedItem else { return .submenuItem }
        while let deeper = item.submenu?.highlightedItem { item = deeper }
        return item.hasSubmenu ? .submenuItemInSubmenu : .itemInSubmenu
    }
}

extension NSApplication {
    /// Whether a window of the user is on screen: the menu bar is not one.
    var showsAWindow: Bool {
        windows.contains { $0.isVisible && !($0 is MenuBarPanel) }
    }
}

/// The titles another app has in the menu bar, through the accessibility API.
private enum MenuBarProbe {
    /// Longest wait for the app's answer, in seconds.
    private static let patience: Float = 0.5

    /// Empty when the app does not answer.
    static func titleWidths(of pid: pid_t) -> [CGFloat] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, patience)
        var bar: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &bar)
        guard let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        var items: CFTypeRef?
        AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &items)
        // The first one is the Apple menu.
        return ((items as? [AXUIElement]) ?? []).dropFirst().map { item in
            var size: CFTypeRef?
            AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &size)
            var result = CGSize.zero
            if let size, CFGetTypeID(size) == AXValueGetTypeID() {
                AXValueGetValue(size as! AXValue, .cgSize, &result)
            }
            return result.width
        }
    }
}

// MARK: - Views

/// Lies just over the menu bar of a screen, and never takes the keyboard from
/// the window the menus act on.
private final class MenuBarPanel: NSPanel {
    private let bar = MenuBarView()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isExcludedFromWindowsMenu = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        hasShadow = false
        // As the menu bar is over a dark wallpaper, and around the notch.
        backgroundColor = .black
        appearance = NSAppearance(named: .darkAqua)
        contentView = bar
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// AppKit keeps windows below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func show(_ titles: [(text: String, menu: NSMenu)], hiding others: [CGFloat], on screen: NSScreen) {
        let layout = MenuBarLayout(
            widths: titles.indices.map { MenuBarView.width(of: titles[$0].text, isApp: $0 == 0) },
            hiding: others,
            notch: screen.notch)
        let height = screen.menuBarHeight
        setFrame(
            NSRect(
                x: screen.frame.minX + MenuBarView.start, y: screen.frame.maxY - height,
                width: layout.end - MenuBarView.start, height: height),
            display: false)
        bar.show(titles, layout: layout)
        orderFrontRegardless()
    }
}

@MainActor
private extension NSScreen {
    /// The notch, from the left edge of the screen.
    var notch: ClosedRange<CGFloat>? {
        guard let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea, left.maxX < right.minX
        else { return nil }
        return left.maxX - frame.minX...right.minX - frame.minX
    }

    var menuBarHeight: CGFloat {
        let height = frame.maxY - visibleFrame.maxY
        return height > 0 ? height : NSApp.mainMenu?.menuBarHeight ?? NSStatusBar.system.thickness
    }
}

private final class MenuBarView: NSView {
    private(set) var titles: [(text: String, menu: NSMenu)] = []
    private var layout = MenuBarLayout(widths: [])
    private var elements: [MenuTitleElement] = []

    /// The title whose menu is open.
    var lit: Int? {
        didSet { needsDisplay = true }
    }

    func show(_ titles: [(text: String, menu: NSMenu)], layout: MenuBarLayout) {
        self.titles = titles
        self.layout = layout
        elements = titles.indices.map { MenuTitleElement(index: $0, bar: self) }
        needsDisplay = true
    }

    // MARK: Drawing

    // Measured on the menu bar of macOS 27.3.
    /// On each side of a title.
    private static let inset: CGFloat = 10
    /// How far the highlight of a title goes past it.
    private static let overhang: CGFloat = 4
    private static let highlightHeight: CGFloat = 24

    /// Where the view starts, from the left edge of the screen: it holds the
    /// highlight of the first title.
    static let start = MenuBarLayout.start - overhang

    private static func attributes(isApp: Bool) -> [NSAttributedString.Key: Any] {
        let font = NSFont.menuBarFont(ofSize: 0)
        return [
            .font: isApp ? NSFont.systemFont(ofSize: font.pointSize, weight: .bold) : font,
            .foregroundColor: NSColor.white,
        ]
    }

    static func width(of text: String, isApp: Bool) -> CGFloat {
        (text as NSString).size(withAttributes: attributes(isApp: isApp)).width + 2 * inset
    }

    func frame(of index: Int) -> NSRect {
        let title = layout.titles[index]
        return NSRect(x: (title.x - Self.start).rounded(), y: 0, width: title.width, height: bounds.height)
    }

    func menuOrigin(of index: Int) -> NSPoint {
        NSPoint(x: frame(of: index).minX - Self.overhang, y: -1)
    }

    override func draw(_ dirtyRect: NSRect) {
        for index in titles.indices {
            let box = frame(of: index)
            if index == lit {
                NSColor.white.withAlphaComponent(0.2).setFill()
                let height = min(Self.highlightHeight, box.height)
                let pill = box.insetBy(dx: -Self.overhang, dy: (box.height - height) / 2)
                NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
            }
            let text = titles[index].text as NSString
            let attributes = Self.attributes(isApp: index == 0)
            text.draw(
                at: NSPoint(
                    x: box.minX + Self.inset,
                    y: ((box.height - text.size(withAttributes: attributes).height) / 2).rounded(.up)),
                withAttributes: attributes)
        }
    }

    // MARK: Mouse

    var titleUnderMouse: Int? {
        guard let window, window.frame.insetBy(dx: 0, dy: -1).contains(NSEvent.mouseLocation) else { return nil }
        return layout.title(at: NSEvent.mouseLocation.x - window.frame.minX + Self.start)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x + Self.start
        guard let index = layout.title(at: x) else { return }
        OwnMenuBar.shared.open(index, in: self)
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .menuBar }
    override func accessibilityLabel() -> String? { "Barre des menus de BetterFinder" }
    override func accessibilityChildren() -> [Any]? { elements }
}

/// A title, for VoiceOver and the like.
private final class MenuTitleElement: NSAccessibilityElement {
    private let index: Int
    private weak var bar: MenuBarView?

    @MainActor
    init(index: Int, bar: MenuBarView) {
        self.index = index
        self.bar = bar
        super.init()
        setAccessibilityParent(bar)
        setAccessibilityRole(.menuBarItem)
        setAccessibilityLabel(bar.titles[index].text)
        setAccessibilityFrameInParentSpace(bar.frame(of: index))
    }

    override func accessibilityPerformPress() -> Bool {
        // Later: the menu keeps this busy until it is closed.
        DispatchQueue.main.async { [index, weak bar] in
            guard let bar else { return }
            OwnMenuBar.shared.open(index, in: bar)
        }
        return true
    }
}
