import Foundation
import os

/// The content of one directory, as read from disk.
public struct DirectoryListing: Sendable {
    public let url: URL
    /// Every entry, hidden ones included, in no particular order.
    public let items: [FileItem]
    /// False for network shares, where per-file disk access must stay rare.
    public let isLocalVolume: Bool
}

/// Reads directories away from the main thread.
///
/// The work runs on a concurrent GCD queue rather than on Swift's cooperative
/// pool: a listing on a network share whose VPN just dropped can block for a
/// long time, and it must not starve the rest of the app.
public enum DirectoryLoader {
    private static let queue = DispatchQueue(
        label: "betterfinder.directory-loader",
        qos: .userInitiated,
        attributes: .concurrent
    )

    private static let itemKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey,
        .fileSizeKey, .contentModificationDateKey,
        .localizedNameKey, .localizedTypeDescriptionKey,
    ]

    public static func load(_ url: URL) async throws -> DirectoryListing {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try loadSync(url) })
            }
        }
    }

    /// Reads a directory only if it takes no longer than `timeout`: for the
    /// main thread, when having the content right now makes a difference and
    /// a short wait does not show. A disk that is slow cannot block it.
    public static func load(_ url: URL, within timeout: TimeInterval) -> DirectoryListing? {
        let result = OSAllocatedUnfairLock<DirectoryListing?>(initialState: nil)
        let done = DispatchSemaphore(value: 0)
        queue.async {
            let listing = try? loadSync(url)
            result.withLock { $0 = listing }
            done.signal()
        }
        guard done.wait(timeout: .now() + timeout) == .success else { return nil }
        return result.withLock { $0 }
    }

    /// The system folder whose content is shown with `url`'s own. macOS keeps
    /// its apps apart, on the sealed system volume: the Finder shows both as
    /// one "Applications", and so does this app.
    static func companion(of url: URL) -> URL? {
        switch url.standardizedFileURL.path {
        case "/Applications": URL(filePath: "/System/Applications")
        case "/Applications/Utilities": URL(filePath: "/System/Applications/Utilities")
        default: nil
        }
    }

    /// `own` followed by the entries of `added` whose name it does not have.
    static func merged(_ own: [URL], with added: [URL]) -> [URL] {
        let names = Set(own.map(\.lastPathComponent))
        return own + added.filter { !names.contains($0.lastPathComponent) }
    }

    /// Blocking variant of `load`. Never call it from the main thread.
    public static func loadSync(_ url: URL) throws -> DirectoryListing {
        var urls = try FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: Array(itemKeys),
            options: []
        )
        if let companion = companion(of: url),
           let added = try? FileManager.default.contentsOfDirectory(
               at: companion,
               includingPropertiesForKeys: Array(itemKeys),
               options: []
           ) {
            urls = merged(urls, with: added)
        }
        let isLocal = (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal ?? true
        return DirectoryListing(url: url, items: urls.map(makeItem), isLocalVolume: isLocal)
    }

    static func makeItem(_ url: URL) -> FileItem {
        let values = try? url.resourceValues(forKeys: itemKeys)
        var isDirectory = values?.isDirectory ?? false
        var isPackage = values?.isPackage ?? false
        var isHidden = values?.isHidden ?? false
        if values?.isSymbolicLink == true {
            // Resource values describe the link itself: look at its target so
            // that a link to a folder can be browsed like a folder, and a link
            // to an app opens the app.
            let target = url.resolvingSymlinksInPath()
            let targetValues = try? target.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            isDirectory = targetValues?.isDirectory ?? false
            isPackage = targetValues?.isPackage ?? false
            // Safari is such a link, flagged as hidden, which the Finder shows.
            if url.path == "/Applications/Safari.app" { isHidden = false }
        }
        let name: String
        if isDirectory, !isPackage, let localized = values?.localizedName {
            name = localized
        } else {
            name = url.lastPathComponent
        }
        return FileItem(
            url: url,
            name: name,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isHidden: isHidden,
            size: isDirectory ? nil : values?.fileSize.map(Int64.init),
            modificationDate: values?.contentModificationDate,
            kind: values?.localizedTypeDescription ?? ""
        )
    }
}
