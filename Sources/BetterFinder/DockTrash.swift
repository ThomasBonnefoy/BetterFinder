import AppKit
import BetterFinderCore

/// The setting that makes a click on the Dock's Trash open BetterFinder, and
/// what it needs: the Accessibility permission, which the user gives in the
/// System Settings and can take back at any time.
@MainActor
@Observable
final class DockTrash {
    enum Status: Equatable {
        case off
        /// Asked for, but macOS does not let BetterFinder see the clicks yet.
        case needsPermission
        case on
    }

    static let shared = DockTrash()
    static let defaultsKey = "OpensDockTrash"

    private(set) var status = Status.off
    @ObservationIgnored private var tap: DockTrashTap?

    private init() {}

    var isWanted: Bool {
        get { UserDefaults.standard.bool(forKey: Self.defaultsKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.defaultsKey)
            update()
            if status == .needsPermission { askPermission() }
        }
    }

    /// Follows the setting, and the permission when it is given or taken back.
    func start() {
        update()
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { _ in
            // The notification comes before the new answer of macOS.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { DockTrash.shared.update() }
        }
    }

    func update() {
        guard isWanted, AXIsProcessTrusted() else {
            tap?.stop()
            tap = nil
            status = isWanted ? .needsPermission : .off
            return
        }
        if tap == nil {
            let new = DockTrashTap { DispatchQueue.main.async { DockTrash.open() } }
            if new.start() { tap = new }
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

    /// Goes back to the Trash when a window or a tab shows it already, rather
    /// than adding a tab at each click.
    private static func open() {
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
