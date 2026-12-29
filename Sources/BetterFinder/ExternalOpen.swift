import AppKit
import BetterFinderCore

/// Receives the folders other apps ask BetterFinder to show: `open <folder>`
/// in a terminal, a folder dropped on the Dock icon, or "Show in Finder" when
/// BetterFinder is the default file viewer.
///
/// The "open documents" Apple event is taken here, before SwiftUI sees it:
/// SwiftUI answers it by opening one more window each time, whatever the
/// settings of the scene, and the folder must go to a tab or to the window
/// already open.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Installed twice: AppKit puts its own handler in place while the app
    /// finishes launching, and a request that launched the app arrives
    /// before the end of it.
    func applicationWillFinishLaunching(_ notification: Notification) {
        installOpenHandler()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installOpenHandler()
        // First: what follows would bring the window forward.
        if LoginItem.isLaunch(NSAppleEventManager.shared().currentAppleEvent) { AppPresence.closeWindows() }
        FileServices.register()
        DockClicks.shared.start()
        OwnMenuBar.shared.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        DockClicks.shared.updateOwnIcon()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppPresence.answerToQuitting()
    }

    private func installOpenHandler() {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleOpenDocuments(_:withReplyEvent:)),
            forEventClass: AEEventClass(kCoreEventClass),
            andEventID: AEEventID(kAEOpenDocuments))
    }

    @objc private func handleOpenDocuments(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let list = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) else { return }
        let urls: [URL]
        if list.numberOfItems > 0 {
            urls = (1...list.numberOfItems).compactMap { list.atIndex($0)?.fileURLValue }
        } else {
            urls = list.fileURLValue.map { [$0] } ?? []
        }
        MainActor.assumeIsolated { ExternalOpen.receive(urls) }
    }
}

@MainActor
enum ExternalOpen {
    /// What the window that last came to the front does with requests.
    /// Returns false when that window is gone.
    private static var handler: (([OpenRequest]) -> Bool)?

    /// Requests that arrived before any window could take them: the app was
    /// just launched by the request, or had no window left.
    private static var pending: [OpenRequest] = []

    static func register(_ handler: @escaping ([OpenRequest]) -> Bool) {
        self.handler = handler
    }

    static func receive(_ urls: [URL]) {
        receive(OpenRequest.requests(from: urls))
    }

    static func receive(_ requests: [OpenRequest]) {
        DockClicks.shared.updateOwnIcon()
        guard !requests.isEmpty else { return }
        if let handler, handler(requests) {
            comeForward()
            return
        }
        pending.append(contentsOf: requests)
        comeForward()
        // If the app is running with no window (it was launched by the request,
        // or its windows were closed), ask for one; it takes the requests when
        // it opens.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard !pending.isEmpty, !NSApp.showsAWindow else { return }
            AppPresence.reopen()
        }
    }

    /// The app that asks lets BetterFinder come forward by itself, but only
    /// when it has an icon in the Dock.
    private static func comeForward() {
        if DockClicks.shared.hidesOwnIcon { AppPresence.bringToFront() } else { NSApp.activate() }
    }

    /// The requests that were waiting, handed over once.
    static func takePending() -> [OpenRequest] {
        defer { pending = [] }
        return pending
    }
}
