import AppKit
import BetterFinderCore

/// The settings that make a click on the Finder or on the Trash of the Dock
/// open BetterFinder, and what they need: the Accessibility permission, which
/// the user gives in the System Settings and can take back at any time.
@MainActor
@Observable
final class DockClicks {
    enum Status: Equatable {
        case off
        /// Something is asked for, but macOS does not let BetterFinder see the clicks yet.
        case needsPermission
        case on
    }

    static let shared = DockClicks()

    /// The icons BetterFinder is to answer for.
    private(set) var wanted: Set<DockItem>
    private(set) var status = Status.off
    @ObservationIgnored private var tap: DockClickTap?
    /// What `tap` was made for.
    @ObservationIgnored private var watched: Set<DockItem> = []

    private init() {
        wanted = Set(DockItem.allCases.filter { UserDefaults.standard.bool(forKey: Self.defaultsKey(for: $0)) })
    }

    private static func defaultsKey(for item: DockItem) -> String {
        switch item {
        case .finder: "OpensDockFinder"
        case .trash: "OpensDockTrash"
        }
    }

    func setWanted(_ isWanted: Bool, for item: DockItem) {
        UserDefaults.standard.set(isWanted, forKey: Self.defaultsKey(for: item))
        if isWanted { wanted.insert(item) } else { wanted.remove(item) }
        update()
        if isWanted, status == .needsPermission { askPermission() }
    }

    /// Follows the settings, and the permission when it is given or taken back.
    func start() {
        update()
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { _ in
            // The notification comes before the new answer of macOS.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { DockClicks.shared.update() }
        }
    }

    func update() {
        let isAllowed = !wanted.isEmpty && AXIsProcessTrusted()
        if !isAllowed || watched != wanted {
            tap?.stop()
            tap = nil
        }
        guard isAllowed else {
            status = wanted.isEmpty ? .off : .needsPermission
            return
        }
        if tap == nil {
            let new = DockClickTap(watching: wanted) { item in
                DispatchQueue.main.async { DockClicks.open(item) }
            }
            if new.start() {
                tap = new
                watched = wanted
            }
        }
        status = tap == nil ? .needsPermission : .on
    }

    func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else { return }
        NSWorkspace.shared.open(url)
    }

    /// Shows macOS's own request, which also adds BetterFinder to the list of
    /// the System Settings.
    private func askPermission() {
        // The value of `kAXTrustedCheckOptionPrompt`, a global variable Swift
        // does not let be read safely.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    private static func open(_ item: DockItem) {
        switch item {
        // As a click on BetterFinder's own icon: its windows come forward, or
        // a new one opens when there is none.
        case .finder: comeToFront()
        case .trash: openTrash()
        }
    }

    /// Goes back to the Trash when a window or a tab shows it already, rather
    /// than adding a tab at each click.
    private static func openTrash() {
        let trash = BrowserModel.normalized(TrashFolder.url)
        if let window = TabSpringLoading.window(showing: .folder(trash)) {
            window.makeKeyAndOrderFront(nil)
        } else {
            // Built by hand: the Trash is a place to show even when macOS does
            // not let its content be read.
            ExternalOpen.receive([OpenRequest(folder: trash)])
        }
        comeToFront()
    }

    /// macOS ignores `NSApp.activate()` from an app in the background that the
    /// user did not click, and here the click never reached anyone. Opening the
    /// app that is already running does bring it forward.
    private static func comeToFront() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }
}
