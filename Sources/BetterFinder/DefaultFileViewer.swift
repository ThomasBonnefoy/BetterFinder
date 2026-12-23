import AppKit
import BetterFinderCore
import UniformTypeIdentifiers

/// Makes BetterFinder the app that shows folders instead of the Finder, and
/// gives the choice back.
///
/// Two system settings are changed (see `FinderReplacement`): the default app
/// for folders, and the global `NSFileViewer` preference that "Show in Finder"
/// reads. Both are the user's own preferences and are restored by `disable()`.
@MainActor
enum DefaultFileViewer {
    static let replacement = FinderReplacement(
        ownBundleID: Bundle.main.bundleIdentifier ?? "com.thomasbonnefoy.BetterFinder")

    static var state: FinderReplacement.State {
        replacement.state(folderHandler: folderHandlerID, fileViewer: fileViewerID)
    }

    /// Bundle identifier of the app macOS opens a folder with.
    private static var folderHandlerID: String? {
        NSWorkspace.shared.urlForApplication(toOpen: .folder).flatMap { Bundle(url: $0)?.bundleIdentifier }
    }

    private static let fileViewerKey = "NSFileViewer" as CFString

    private static var fileViewerID: String? {
        CFPreferencesCopyValue(
            fileViewerKey, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        ) as? String
    }

    private static func setFileViewer(_ bundleID: String?) throws {
        CFPreferencesSetValue(
            fileViewerKey, bundleID as CFString?,
            kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(
            kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        else { throw Failure(errorDescription: "macOS n'a pas enregistré le réglage.") }
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// macOS 27 rejects any change of the default app for folders (paramErr,
    /// even for the Finder itself). That refusal is not a failure of the whole:
    /// "Show in Finder" is still redirected, and `state` tells the settings
    /// what was obtained.
    static func enable() async throws {
        try setFileViewer(replacement.ownBundleID)
        try? await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: .folder)
    }

    static func disable() async throws {
        try setFileViewer(replacement.restoredFileViewer)
        // Nothing to give back when folders never left the Finder, and macOS 27
        // would refuse the call.
        guard folderHandlerID == replacement.ownBundleID else { return }
        guard let finder = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: replacement.restoredFolderHandler)
        else { throw Failure(errorDescription: "Le Finder est introuvable.") }
        try await NSWorkspace.shared.setDefaultApplication(at: finder, toOpen: .folder)
    }
}
