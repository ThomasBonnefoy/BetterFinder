import AppKit
import BetterFinderCore

/// Opens a tab when files are dragged over it and held there, like the Finder
/// does, so that files can be dragged from one tab to another: drag them to
/// the tab, wait a moment, and the tab comes to the front, ready to take
/// them.
///
/// The tab bar is the one of macOS, and it takes no part in a drag: no view
/// of it can be given as a place to drop. So nothing is registered anywhere:
/// while files are being dragged, a timer looks at where the pointer is.
///
/// This relies on the names of AppKit's own views (`NSTabBar`, `NSTabButton`);
/// when they are not found, the tabs just do not open by themselves.
@MainActor
enum TabSpringLoading {
    private static var timer: Timer?
    private static var hover = HoverTimer<ObjectIdentifier>(delay: 0.7)
    /// Change count of the drag pasteboard the last time no button was down:
    /// a different one means that something is being dragged now, and not
    /// that the pasteboard still holds an old drag.
    private static var idleChangeCount = NSPasteboard(name: .drag).changeCount

    /// Starts watching, once for the whole app.
    static func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated { tick() }
        }
        // Common modes: a drag runs the run loop in its own mode.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static func tick() {
        let board = NSPasteboard(name: .drag)
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            idleChangeCount = board.changeCount
            hover.reset()
            return
        }
        guard board.changeCount != idleChangeCount,
              board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        else {
            hover.reset()
            return
        }
        let target = tabUnderPointer()
        if hover.update(target.map(ObjectIdentifier.init)), let target {
            target.tabGroup?.selectedWindow = target
        }
    }

    /// The window of the tab bar tab under the pointer, when it is not the
    /// one in front already.
    private static func tabUnderPointer() -> NSWindow? {
        let pointer = NSEvent.mouseLocation
        for window in NSApp.windows where window.isVisible {
            guard let tabs = window.tabbedWindows, tabs.count > 1 else { continue }
            let buttons = tabButtons(of: window)
            // One button per tab, or the order cannot be trusted.
            guard buttons.count == tabs.count else { continue }
            for (button, tab) in zip(buttons, tabs) {
                let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
                if frame.contains(pointer) {
                    return tab.tabGroup?.selectedWindow === tab ? nil : tab
                }
            }
        }
        return nil
    }

    /// The buttons of a window's tab bar, left to right: the order of its tabs.
    static func tabButtons(of window: NSWindow) -> [NSView] {
        guard let root = window.contentView?.superview else { return [] }
        return descendants(named: "NSTabButton", of: root)
            .sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
    }

    private static func descendants(named name: String, of view: NSView) -> [NSView] {
        let own = NSStringFromClass(type(of: view)) == name ? [view] : []
        return own + view.subviews.flatMap { descendants(named: name, of: $0) }
    }
}
