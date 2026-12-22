import Foundation

/// What to do with an item whose name is already taken where it goes.
public enum ConflictResolution: Equatable, Sendable {
    /// The old item goes to the Trash. Fails, leaving it alone, on a volume
    /// that has none.
    case replace
    /// The old item is deleted for good if it cannot go to the Trash. Only
    /// offered after saying so.
    case replaceForever
    /// The new item gets a number. This is also what happens without an answer.
    case keepBoth
    /// Folders only: the content of one is added to the other.
    case merge
    case skip
}

/// The answers given for a copy or a move, by source.
public struct ConflictResolutions: Equatable, Sendable {
    // By path: the URL of a folder may or may not end with a slash.
    private var byPath: [String: ConflictResolution] = [:]

    public init() {}

    public subscript(source: URL) -> ConflictResolution? {
        get { byPath[source.path] }
        set { byPath[source.path] = newValue }
    }
}

/// An item about to be copied or moved onto a name that is taken.
public struct TransferConflict: Identifiable, Equatable, Sendable {
    public enum Kind: Hashable, Sendable {
        case files
        case folders
        /// A folder on one side only.
        case mixed
    }

    public struct Side: Equatable, Sendable {
        public let url: URL
        public let isDirectory: Bool
        /// `nil` for a folder.
        public let size: Int64?
        public let modified: Date?
    }

    public let source: Side
    public let existing: Side
    public let kind: Kind
    public let allowed: [ConflictResolution]
    public var id: String { source.url.path }
}

/// Finds the conflicts of a copy or a move before it starts. It reads the
/// disk: never call it from the main thread.
public enum ConflictScanner {
    public static func conflicts(of sources: [URL], into folder: URL, hasTrash: Bool) -> [TransferConflict] {
        sources.compactMap { source in
            // Already there: a copy gets its "Copie" name, a move does nothing.
            if TransferRules.sameFolder(source.deletingLastPathComponent(), folder) { return nil }
            let destination = folder.appending(path: source.lastPathComponent)
            guard FileNaming.itemExists(destination) else { return nil }
            return conflict(source, destination, sources: sources, hasTrash: hasTrash)
        }
    }

    /// The conflicts inside two folders that are going to be merged. Folders
    /// present on both sides merge without a question.
    public static func conflicts(
        merging source: URL,
        into destination: URL,
        sources: [URL],
        hasTrash: Bool
    ) -> [TransferConflict] {
        ((try? TransferRules.children(of: source)) ?? []).flatMap { child -> [TransferConflict] in
            let existing = destination.appending(path: child.lastPathComponent)
            guard FileNaming.itemExists(existing), child.lastPathComponent != ".DS_Store" else { return [] }
            if TransferRules.isFolder(child), TransferRules.isFolder(existing) {
                return conflicts(merging: child, into: existing, sources: sources, hasTrash: hasTrash)
            }
            return [conflict(child, existing, sources: sources, hasTrash: hasTrash)]
        }
    }

    /// Whether what is replaced in `folder` can go to a Trash.
    public static func hasTrash(for folder: URL) -> Bool {
        (try? FileManager.default.url(
            for: .trashDirectory, in: .userDomainMask, appropriateFor: folder, create: false
        )) != nil
    }

    private static func conflict(
        _ source: URL,
        _ existing: URL,
        sources: [URL],
        hasTrash: Bool
    ) -> TransferConflict {
        let folders = (TransferRules.isFolder(source), TransferRules.isFolder(existing))
        let kind: TransferConflict.Kind = switch folders {
        case (true, true): .folders
        case (false, false): .files
        default: .mixed
        }
        var allowed: [ConflictResolution] = [.keepBoth, .skip]
        // Replacing what holds one of the sources would destroy it.
        if !sources.contains(where: { TransferRules.isOrContains(existing, $0) }) {
            if kind == .folders { allowed.insert(.merge, at: 0) }
            allowed.insert(hasTrash ? .replace : .replaceForever, at: 0)
        }
        return TransferConflict(source: side(source), existing: side(existing), kind: kind, allowed: allowed)
    }

    private static func side(_ url: URL) -> TransferConflict.Side {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
        let isDirectory = values?.isDirectory ?? false
        return TransferConflict.Side(
            url: url,
            isDirectory: isDirectory,
            size: isDirectory ? nil : values?.fileSize.map(Int64.init),
            modified: values?.contentModificationDate
        )
    }
}

/// What the scanner and the executor must agree on.
enum TransferRules {
    /// A folder that can be merged: not a link, and not a package such as an
    /// app, which only makes sense whole.
    static func isFolder(_ url: URL) -> Bool {
        let fresh = URL(filePath: url.path)
        let values = try? fresh.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
        return values?.isDirectory == true && values?.isSymbolicLink != true && values?.isPackage != true
    }

    static func children(of folder: URL) throws -> [URL] {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        return names.sorted().map { folder.appending(path: $0) }
    }

    static func sameFolder(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.resolvingSymlinksInPath().path == rhs.resolvingSymlinksInPath().path
    }

    /// A path to compare with: links of the parent followed, not the item's
    /// own, and without the letter case most disks ignore.
    static func key(_ url: URL) -> String {
        url.deletingLastPathComponent().resolvingSymlinksInPath()
            .appending(path: url.lastPathComponent).path.lowercased()
    }

    static func isOrContains(_ item: URL, _ other: URL) -> Bool {
        let outer = key(item)
        let inner = key(other)
        return inner == outer || inner.hasPrefix(outer + "/")
    }
}
