import AppKit

/// Brings BetterFinder to the front, with or without an icon in the Dock.
///
/// macOS ignores `NSApp.activate()` from an app in the background that the
/// user did not click. Opening the app that is already running does bring it
/// forward, but only when it has an icon. Without one, it takes the
/// Accessibility permission, which that mode needs anyway (see `DockClicks`).
@MainActor
enum AppPresence {
    private static var hasIcon: Bool { !DockClicks.shared.hidesOwnIcon }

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

    // MARK: - Quitting

    /// Set by `quit`, from the menu in the Dock.
    private static var isQuitting = false

    static func quit() {
        isQuitting = true
        NSApp.terminate(nil)
        // Only reached when something refused.
        isQuitting = false
    }

    /// Whether a request to quit only closes the windows. Without an icon of
    /// its own, BetterFinder answers for the Finder's, which would go back to
    /// the Finder if it quit: Command-Q then leaves it running, as the Finder
    /// always is, and only "Quitter BetterFinder" chosen in a menu quits.
    /// macOS asks with an Apple event, when the session ends for instance, and
    /// is never refused.
    static func staysRunning(hasIcon: Bool, isChosenInMenu: Bool, isAskedByEvent: Bool) -> Bool {
        !hasIcon && !isChosenInMenu && !isAskedByEvent
    }

    static func answerToQuitting() -> NSApplication.TerminateReply {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let isAskedByEvent = event?.eventClass == AEEventClass(kCoreEventClass)
            && event?.eventID == AEEventID(kAEQuitApplication)
        let isChosen = isQuitting || OwnMenuBar.shared.isChoosing
        guard staysRunning(hasIcon: hasIcon, isChosenInMenu: isChosen, isAskedByEvent: isAskedByEvent)
        else { return .terminateNow }
        closeWindows()
        return .terminateCancel
    }

    /// Closes every window but the ones that wait for an answer, then gives
    /// the keyboard back to the app that was there before: without an icon,
    /// macOS still has its menu bar on screen.
    private static func closeWindows() {
        let windows = TabSpringLoading.browserWindows
            + NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.closable) }
        for window in windows where window.attachedSheet == nil && (window.isVisible || window.isMiniaturized) {
            window.close()
        }
        guard TabSpringLoading.browserWindows.isEmpty,
              let previous = NSWorkspace.shared.menuBarOwningApplication, previous != .current
        else { return }
        NSApp.yieldActivation(to: previous)
        previous.activate(from: .current)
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
