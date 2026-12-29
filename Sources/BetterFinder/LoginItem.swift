import AppKit
import ServiceManagement

/// Opens BetterFinder when the session starts, as macOS's "Ouvrir avec la
/// session" list does.
///
/// macOS reopens by itself the apps that were running, but not those without
/// an icon in the Dock: BetterFinder would then be missing after a restart,
/// and the clicks it answers for would go back to the Finder (see `DockClicks`).
@MainActor
enum LoginItem {
    enum State: Equatable {
        case off
        case on
        /// Asked for, but turned off by the user in the System Settings.
        case needsApproval
        /// macOS opens the very copy that asks: one outside the Applications
        /// folder, such as a build, may be gone at the next start.
        case notInstalled
    }

    static var state: State {
        state(for: SMAppService.mainApp.status, isInstalled: isInstalled(Bundle.main.bundleURL))
    }

    static func setEnabled(_ isEnabled: Bool) throws {
        if isEnabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    static func state(for status: SMAppService.Status, isInstalled: Bool) -> State {
        switch status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        default: isInstalled ? .off : .notInstalled
        }
    }

    static func isInstalled(_ app: URL) -> Bool {
        let folder = app.standardizedFileURL.deletingLastPathComponent().pathComponents
        return FileManager.default
            .urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
            .contains { folder.starts(with: $0.standardizedFileURL.pathComponents) }
    }

    /// Whether `event`, the one being answered while the app finishes
    /// launching, says that macOS opened it with the session.
    static func isLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.eventClass == AEEventClass(kCoreEventClass)
            && event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
                == OSType(keyAELaunchedAsLogInItem)
    }
}
