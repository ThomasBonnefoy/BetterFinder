import AppKit
import BetterFinderCore
import SwiftUI

/// Opens browser windows as tabs of an existing window.
///
/// Tabs are the native window tabs of macOS, like in the Finder: each tab is
/// a window of its own. SwiftUI opens a window without saying where or with
/// what, so the request waits here until the new window picks it up.
@MainActor
enum WindowTabs {
    /// Identifier of the browser window scene.
    static let sceneID = "browser"

    private static var pendingLocations: [BrowserLocation] = []
    private static var pendingItems: [URL?] = []
    private static var takenItem: URL?
    private static var pendingHosts: [WeakWindow] = []

    /// Announces a window about to be opened: it will show `location`, as a
    /// tab of `host`.
    /// `item` is the item to select once the folder is shown.
    static func request(_ location: BrowserLocation, selecting item: URL? = nil, in host: NSWindow?) {
        pendingLocations.append(location)
        pendingItems.append(item)
        pendingHosts.append(WeakWindow(window: host))
    }

    /// What a window that just opened was asked to show, if anything.
    /// Ask for the item to select (`takeItem`) right after.
    static func takeLocation() -> BrowserLocation? {
        guard !pendingLocations.isEmpty else {
            takenItem = nil
            return nil
        }
        takenItem = pendingItems.isEmpty ? nil : pendingItems.removeFirst()
        return pendingLocations.removeFirst()
    }

    /// The item to select in the location `takeLocation` just returned, if
    /// the request named one.
    static func takeItem() -> URL? {
        defer { takenItem = nil }
        return takenItem
    }

    /// Puts a window that just opened in the tab bar of the window that
    /// asked for it, right after the tab it was asked from.
    static func adopt(_ window: NSWindow) {
        guard !pendingHosts.isEmpty else { return }
        guard let host = pendingHosts.removeFirst().window, host !== window,
              host.tabbedWindows?.contains(window) != true
        else { return }
        host.addTabbedWindow(window, ordered: .above)
    }

    // MARK: - Going to a tab

    /// The position of the tab that the shortcut numbered `number` (from 1)
    /// shows among `count` tabs, or `nil` when there is none. Like in a web
    /// browser, 9 is the last one, however many there are.
    static func tabIndex(forShortcut number: Int, count: Int) -> Int? {
        guard count > 0, number >= 1 else { return nil }
        if number == 9 { return count - 1 }
        return number <= count ? number - 1 : nil
    }

    static func selectTab(_ number: Int, in window: NSWindow? = NSApp.keyWindow) {
        guard let tabs = window?.tabbedWindows,
              let index = tabIndex(forShortcut: number, count: tabs.count)
        else { return }
        tabs[index].makeKeyAndOrderFront(nil)
    }

    /// The position of the tab `step` places to the right of `index` (to the
    /// left when negative), going round at both ends.
    static func tabIndex(from index: Int, step: Int, count: Int) -> Int {
        ((index + step) % count + count) % count
    }

    static func selectNeighbourTab(_ step: Int, of window: NSWindow? = NSApp.keyWindow) {
        guard let window, let tabs = window.tabbedWindows,
              let index = tabs.firstIndex(of: window)
        else { return }
        tabs[tabIndex(from: index, step: step, count: tabs.count)].makeKeyAndOrderFront(nil)
    }

    // MARK: - The tab bar's "+" button

    private static let newWindowForTab = #selector(NSResponder.newWindowForTab(_:))

    /// Removes the "+" button from the tab bar a window may show: the toolbar
    /// has a "new tab" button that is always visible, the tab bar one would
    /// be a second one.
    ///
    /// AppKit draws that button when the window's controller answers
    /// `newWindowForTab:`, and SwiftUI's controller does. There is no setting
    /// for it, so the controller is given a subclass, made on the spot, that
    /// says it does not.
    static func removeNewTabButton(from window: NSWindow) {
        guard let controller = window.windowController,
              controller.responds(to: newWindowForTab),
              let original = object_getClass(controller)
        else { return }

        let name = "BetterFinderNoNewTabButton_\(NSStringFromClass(original))"
        if let existing = NSClassFromString(name) {
            object_setClass(controller, existing)
            return
        }

        let selector = #selector(NSObject.responds(to:))
        guard let method = class_getInstanceMethod(original, selector),
              let subclass = objc_allocateClassPair(original, name, 0)
        else { return }
        typealias RespondsTo = @convention(c) (AnyObject, Selector, Selector) -> Bool
        let inherited = unsafeBitCast(method_getImplementation(method), to: RespondsTo.self)
        let hidden = newWindowForTab
        let answer: @convention(block) (AnyObject, Selector) -> Bool = { object, asked in
            asked == hidden ? false : inherited(object, selector, asked)
        }
        class_addMethod(subclass, selector, imp_implementationWithBlock(answer), method_getTypeEncoding(method))
        objc_registerClassPair(subclass)
        object_setClass(controller, subclass)
    }

    private struct WeakWindow {
        weak var window: NSWindow?
    }
}

/// Reports the AppKit window a SwiftUI view ends up in.
struct WindowReader: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = ReaderView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? ReaderView)?.onWindow = onWindow
    }

    private final class ReaderView: NSView {
        var onWindow: (@MainActor (NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                onWindow?(window)
            }
        }
    }
}
