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
    @ObservationIgnored private var menus: Set<DockItem> = []

    /// Asked for: the Finder's icon is the only one, and BetterFinder has none
    /// of its own. macOS always keeps the Finder's in the Dock.
    private(set) var wantsSingleIcon: Bool
    private static let singleIconKey = "HidesOwnDockIcon"

    /// Whether BetterFinder goes without an icon now. To ask rather than
    /// `NSApp.activationPolicy()`: that one asks macOS each time, and answers
    /// "regular" when macOS happens not to reply.
    var hidesOwnIcon: Bool { wantsSingleIcon && wanted.contains(.finder) && status == .on }

    private init() {
        wantsSingleIcon = UserDefaults.standard.bool(forKey: Self.singleIconKey)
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

    func setWantsSingleIcon(_ isWanted: Bool) {
        UserDefaults.standard.set(isWanted, forKey: Self.singleIconKey)
        wantsSingleIcon = isWanted
        update()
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
        // For what brings BetterFinder forward without a request it sees.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { DockClicks.shared.updateOwnIcon() }
        }
    }

    func update() {
        // Last: BetterFinder only gives up its own icon once the Finder's
        // answers for it, and takes it back as soon as it does not.
        defer { updateOwnIcon() }
        let isAllowed = !wanted.isEmpty && AXIsProcessTrusted()
        let wantedMenus: Set<DockItem> = wantsSingleIcon && wanted.contains(.finder) ? [.finder] : []
        if !isAllowed || watched != wanted || menus != wantedMenus {
            tap?.stop()
            tap = nil
        }
        guard isAllowed else {
            status = wanted.isEmpty ? .off : .needsPermission
            return
        }
        if tap == nil {
            let new = DockClickTap(watching: wanted, menus: wantedMenus) { action in
                // Not the main queue: it would be stuck for as long as the
                // menu is open. The common modes include an open menu.
                CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) {
                    MainActor.assumeIsolated { DockClicks.perform(action) }
                }
                CFRunLoopWakeUp(CFRunLoopGetMain())
            }
            if new.start() {
                tap = new
                watched = wanted
                menus = wantedMenus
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

    /// Without an icon, an app has no menu bar either (see `OwnMenuBar`), nor
    /// a place in the app switcher (Command-Tab): macOS ties the three together.
    ///
    /// To call at each request from outside: macOS gives the icon back every
    /// time something opens BetterFinder while it runs, be it a folder, "Show
    /// in Finder" or the app itself, and has no notification for it.
    func updateOwnIcon() {
        defer { OwnMenuBar.shared.update() }
        let policy: NSApplication.ActivationPolicy = hidesOwnIcon ? .accessory : .regular
        guard NSApp.activationPolicy() != policy else { return }
        let wasActive = NSApp.isActive
        NSApp.setActivationPolicy(policy)
        // macOS puts the app in the background when it loses its icon.
        if wasActive { DispatchQueue.main.async { AppPresence.bringToFront() } }
    }

    private static func perform(_ action: DockClickTap.Action) {
        // A click on the icon closes the menu it had opened, like in the Dock.
        let hadMenu = DockMenu.close()
        switch action {
        case .open(let item): open(item)
        case .showMenu(_, let point): if !hadMenu { DockMenu.show(at: point) }
        }
    }

    private static func open(_ item: DockItem) {
        switch item {
        case .finder: AppPresence.reopen()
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
        AppPresence.bringToFront()
    }
}
