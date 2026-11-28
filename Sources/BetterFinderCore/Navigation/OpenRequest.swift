import Foundation

/// A place another app (or `open` in a terminal) asked BetterFinder to show:
/// a folder, or an item inside its folder, like "Show in Finder" does.
public struct OpenRequest: Equatable, Sendable {
    /// The folder to show.
    public let folder: URL
    /// The item to select in that folder, when the request named one.
    public let item: URL?

    public init(folder: URL, item: URL? = nil) {
        self.folder = folder
        self.item = item
    }

    /// What a URL asks for:
    /// - a folder (or a link to one): that folder;
    /// - a file, or a package such as an app, which is a file for the user:
    ///   its folder, with the item selected;
    /// - anything else (not a file URL, missing item): nothing.
    public init?(url: URL) {
        guard url.isFileURL else { return nil }
        let given = Self.normalized(url)
        let resolved = Self.normalized(given.resolvingSymlinksInPath())
        guard let values = try? resolved.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else {
            return nil
        }
        if values.isDirectory == true, values.isPackage != true {
            self.init(folder: resolved)
        } else {
            let parent = Self.normalized(given.deletingLastPathComponent())
            self.init(folder: parent, item: given)
        }
    }

    /// The requests of several URLs, in order, without the ones that ask for
    /// nothing and without repeats.
    public static func requests(from urls: [URL]) -> [OpenRequest] {
        var seen: [OpenRequest] = []
        for url in urls {
            guard let request = OpenRequest(url: url), !seen.contains(request) else { continue }
            seen.append(request)
        }
        return seen
    }

    private static func normalized(_ url: URL) -> URL {
        URL(filePath: url.standardizedFileURL.path, directoryHint: .notDirectory)
    }
}
