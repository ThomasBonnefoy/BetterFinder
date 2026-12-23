import AppKit

/// Brings BetterFinder to the front, with or without an icon in the Dock.
///
/// macOS ignores `NSApp.activate()` from an app in the background that the
/// user did not click. Opening the app that is already running does bring it
/// forward, but only when it has an icon. Without one, it takes the
/// Accessibility permission, which that mode needs anyway (see `DockClicks`).
@MainActor
enum AppPresence {
    private static var hasIcon: Bool { NSApp.activationPolicy() == .regular }

    /// Only comes forward: no window opens when there is none, as long as
    /// BetterFinder has no icon.
    static func bringToFront() {
        guard !hasIcon else {
            openAgain()
            return
        }
        if NSApp.isHidden { NSApp.unhide(nil) }
        let pid = ProcessInfo.processInfo.processIdentifier
        // Not here: the request comes back to the main thread to be answered.
        DispatchQueue.global(qos: .userInteractive).async {
            AXUIElementSetAttributeValue(
                AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        }
    }

    /// As a click on BetterFinder's own icon: its windows come forward, one
    /// leaves the Dock when they are all there, or a new one opens when there
    /// is none.
    static func reopen() {
        guard !hasIcon else {
            // macOS makes the app "reopen", and SwiftUI does the rest.
            openAgain()
            return
        }
        let windows = TabSpringLoading.browserWindows
        if windows.isEmpty, !NSApp.isHidden {
            pressMenuBarItem(key: "n")
        } else if windows.allSatisfy(\.isMiniaturized) {
            windows.first?.deminiaturize(nil)
        }
        bringToFront()
    }

    private static func openAgain() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }

    /// Does what the item of the menu bar with the shortcut Command-`key`
    /// does. SwiftUI makes these items and offers no other way to them; they
    /// exist even while the menu bar is not shown.
    static func pressMenuBarItem(key: String) {
        for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
            menu.update()
            if let index = menu.items.firstIndex(where: {
                $0.keyEquivalent == key && $0.keyEquivalentModifierMask == .command
            }) {
                menu.performActionForItem(at: index)
                return
            }
        }
    }
}
