import Foundation

/// Whether BetterFinder stands in for the Finder when something asks to show
/// a folder.
///
/// Two settings of macOS decide it:
/// - the default app for folders (`public.folder`): what `open <folder>` and a
///   double-click on a folder in other apps use. macOS 27 refuses to change it,
///   for any app, so it may stay with the Finder;
/// - `NSFileViewer`, the global preference "Show in Finder" reads.
///
/// The Finder itself (desktop, Dock, trash, mounting, open and save panels)
/// keeps running either way: macOS restarts it, it cannot be replaced.
public struct FinderReplacement: Equatable, Sendable {
    /// Bundle identifier of the Finder, which is what macOS uses when nothing
    /// else is chosen.
    public static let finderBundleID = "com.apple.finder"

    public enum State: Equatable, Sendable {
        /// Both settings name BetterFinder.
        case on
        /// Neither does.
        case off
        /// "Show in Finder" goes to BetterFinder, folders still open in the
        /// Finder: all that macOS 27 allows.
        case revealOnly
        /// Folders open in BetterFinder, "Show in Finder" does not (something
        /// else changed it).
        case foldersOnly
    }

    public let ownBundleID: String

    public init(ownBundleID: String) {
        self.ownBundleID = ownBundleID
    }

    /// `folderHandler` and `fileViewer` are the bundle identifiers macOS
    /// reports, nil when none is set.
    public func state(folderHandler: String?, fileViewer: String?) -> State {
        let handles = folderHandler == ownBundleID
        let views = fileViewer == ownBundleID
        switch (handles, views) {
        case (true, true): return .on
        case (false, false): return .off
        case (false, true): return .revealOnly
        case (true, false): return .foldersOnly
        }
    }

    /// The value to give `NSFileViewer` to restore the system's choice: it is
    /// removed rather than set to the Finder, as if it had never been set.
    public var restoredFileViewer: String? { nil }

    /// The default folder app to restore.
    public var restoredFolderHandler: String { Self.finderBundleID }
}
