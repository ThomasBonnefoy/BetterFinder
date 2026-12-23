import AppKit
import BetterFinderCore

/// Files dragged over a tab: they can be dropped right on it, into the folder
/// it shows, and holding them there opens the tab, like the Finder does, to
/// drop them into one of its sub-folders.
///
/// The tab bar is the one of macOS, and it takes no part in a drag. So while
/// files are being dragged, a timer looks at where the pointer is, and lays a
/// view over each tab to receive them.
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

    /// What each browser window shows, to know where a drop on its tab goes.
    private static let models = NSMapTable<NSWindow, BrowserModel>.weakToWeakObjects()

    static func register(_ model: BrowserModel, for window: NSWindow) {
        models.setObject(model, forKey: window)
    }

    /// An open window, or a tab in the background, that shows `location`.
    static func window(showing location: BrowserLocation) -> NSWindow? {
        browserWindows.first { models.object(forKey: $0)?.location == location }
    }

    /// The open browser windows, tabs in the background included, each once.
    static var browserWindows: [NSWindow] {
        var seen = Set<ObjectIdentifier>()
        return NSApp.windows
            .filter { $0.isVisible || $0.isMiniaturized }
            .flatMap { $0.tabbedWindows ?? [$0] }
            .filter { models.object(forKey: $0) != nil && seen.insert(ObjectIdentifier($0)).inserted }
    }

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
        addDropViews()
        let target = tabUnderPointer()
        if hover.update(target.map(ObjectIdentifier.init)), let target {
            target.tabGroup?.selectedWindow = target
        }
    }

    private static func addDropViews() {
        for window in NSApp.windows where window.isVisible && (window.tabbedWindows?.count ?? 0) > 1 {
            for button in tabButtons(of: window) where !button.subviews.contains(where: { $0 is TabDropView }) {
                let view = TabDropView(frame: button.bounds)
                view.autoresizingMask = [.width, .height]
                button.addSubview(view)
            }
        }
    }

    /// The model and the folder of the tab whose button is `button`.
    fileprivate static func destination(of button: NSView) -> (model: BrowserModel, folder: URL)? {
        guard let window = button.window, let tabs = window.tabbedWindows else { return nil }
        let buttons = tabButtons(of: window)
        guard buttons.count == tabs.count, let index = buttons.firstIndex(of: button),
              let model = models.object(forKey: tabs[index]),
              let folder = model.dropFolder
        else { return nil }
        return (model, folder)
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

/// Laid over a tab's button: takes the files dropped on it. Clicks go through
/// it to the button.
private final class TabDropView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func urls(_ info: any NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
    }

    private func operation(_ info: any NSDraggingInfo) -> NSDragOperation {
        guard let button = superview,
              let folder = TabSpringLoading.destination(of: button)?.folder,
              let mode = BrowserModel.dropMode(for: urls(info), into: folder)
        else { return [] }
        return mode == .copy ? .copy : .move
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        operation(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        operation(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let button = superview,
              let destination = TabSpringLoading.destination(of: button)
        else { return false }
        return destination.model.drop(urls(sender), into: destination.folder)
    }
}
