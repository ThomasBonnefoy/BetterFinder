import Foundation

/// Has the Finder empty the Trash, for what BetterFinder is not allowed to
/// delete: an item of the administrator for instance. The Finder can ask for
/// the password, which stays between macOS and the user.
///
/// The Finder has no way to delete some items only, and its Trash is also the
/// one of every other disk: it is only asked when all it would delete is what
/// the user agreed to.
public enum FinderTrash {
    public enum Failure: Error, Equatable, Sendable {
        /// The user (or macOS) refused to let the app control the Finder.
        case notAllowed
        /// The Trash holds something else than the items agreed on: nothing
        /// was deleted.
        case holdsMore
        /// The Finder could not do it; the text is its own explanation.
        case failed(String)
    }

    /// Error number of the script for `holdsMore`.
    static let holdsMoreCode = 9001

    /// Gets the paths as arguments, only to count them. Emptying can wait for
    /// a password: the usual limit of two minutes would be too short.
    static let scriptLines = [
        "on run argv",
        "tell application \"Finder\"",
        "if (count of items of trash) is not (count of argv) then error \"holds more\" number \(holdsMoreCode)",
        "activate",
        "with timeout of 3600 seconds",
        "empty trash",
        "end timeout",
        "end tell",
        "end run",
    ]

    public static let osascript: TrashPutBack.Runner = { TrashPutBack.run(scriptLines, with: $0) }

    /// Empties the Trash if `urls` is all it holds. Returns `nil` on success,
    /// and also when the user gave up in the Finder, who knows it already.
    public static func empty(
        of urls: [URL],
        trash: URL = TrashFolder.url,
        runner: @escaping TrashPutBack.Runner = osascript
    ) async -> Failure? {
        guard !urls.isEmpty else { return nil }
        guard await holdsOnly(urls, trash: trash) else { return .holdsMore }
        let paths = urls.map(\.path)
        return await Task.detached(priority: .userInitiated) {
            failure(from: runner(paths))
        }.value
    }

    /// Whether `urls` is all there is in the Trash.
    public static func holdsOnly(_ urls: [URL], trash: URL = TrashFolder.url) async -> Bool {
        guard let contents = try? await TrashFolder.contents(of: trash) else { return false }
        return Set(contents.map(\.standardizedFileURL.path)) == Set(urls.map(\.standardizedFileURL.path))
    }

    static func failure(from result: TrashPutBack.ScriptResult) -> Failure? {
        guard result.status != 0 else { return nil }
        // -128: "user canceled".
        if result.message.contains("(-128)") { return nil }
        if result.message.contains("(\(holdsMoreCode))") { return .holdsMore }
        switch TrashPutBack.failure(from: result) {
        case nil: return nil
        case .notAllowed: return .notAllowed
        case .failed(let message):
            return .failed(result.message.isEmpty ? "Le Finder n'a pas pu vider la corbeille." : message)
        }
    }
}
