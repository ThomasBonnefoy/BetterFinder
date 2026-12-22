import Darwin
import Foundation

/// Copies and moves.
///
/// Nothing is lost on the way: an item being replaced is only taken away once
/// its successor is entirely on the same volume, and put back if the last
/// step fails.
extension FileOperationExecutor {
    private struct ReplaceNeedsTrash: Error {}

    private struct SameFolderTwice: LocalizedError {
        var errorDescription: String? {
            "La source et la destination sont le même dossier, atteint par deux chemins (partage monté deux fois ?). Rien n'a été touché."
        }
    }

    private struct TransferState {
        let isMove: Bool
        let sources: [URL]
        let resolutions: ConflictResolutions
        let copier: ItemCopier
        var doneBytes: Int64 = 0
        /// Items this operation put in place: none of them may be replaced.
        var created: [URL] = []
        /// One inverse per change made, in the order of the changes.
        var journal: [FileOperation] = []
    }

    func transfer(
        _ sources: [URL],
        to folder: URL,
        isMove: Bool,
        resolutions: ConflictResolutions,
        monitor: TransferMonitor
    ) -> FileOperationOutcome {
        var state = TransferState(
            isMove: isMove,
            sources: sources,
            resolutions: resolutions,
            copier: ItemCopier(monitor: monitor)
        )
        // Within a volume a move is a rename, over at once: only what is
        // copied has bytes to count.
        let sizes: [Int64] = sources.map { source in
            if resolutions[source] == .skip || (isMove && isSameVolume(source, folder)) { return 0 }
            return state.copier.size(of: source)
        }
        monitor.setTotal(sizes.reduce(0, +))

        var affected: [URL] = []
        var failure: FileOperationFailure?
        var cancelled = false

        for (index, source) in sources.enumerated() {
            let isHere = TransferRules.sameFolder(source.deletingLastPathComponent(), folder)
            // Moving something where it already is changes nothing.
            if isMove, isHere { continue }
            let remaining = Array(sources[index...])
            if contains(source, folder) {
                failure = FileOperationFailure(reason: .intoItself, url: source, remaining: remaining)
                break
            }
            let start = state.doneBytes
            do {
                if monitor.isCancelled { throw ItemCopier.Cancelled() }
                if isHere {
                    let destination = FileNaming.copyURL(
                        for: source.lastPathComponent,
                        in: folder,
                        isDirectory: Self.isDirectory(source),
                        suffix: copySuffix
                    )
                    try place(source, at: destination, size: sizes[index], state: &state)
                    affected.append(destination)
                } else if let destination = try transferItem(source, into: folder, size: sizes[index], state: &state) {
                    affected.append(destination)
                }
                state.doneBytes = start + sizes[index]
                monitor.report(doneBytes: state.doneBytes)
            } catch is ItemCopier.Cancelled {
                cancelled = true
                break
            } catch is ReplaceNeedsTrash {
                failure = FileOperationFailure(reason: .replaceNeedsTrash, url: source, remaining: remaining)
                break
            } catch {
                failure = Self.failure(error, url: source, remaining: remaining)
                break
            }
        }
        return FileOperationOutcome(
            affected: affected,
            undo: Self.undo(from: state.journal),
            failure: failure,
            isCancelled: cancelled
        )
    }

    /// Puts one item into `folder` as answered for it. Returns where it is,
    /// or `nil` when it was skipped. `size` is `nil` inside a merged folder,
    /// where it is measured when needed.
    private func transferItem(
        _ source: URL,
        into folder: URL,
        size: Int64?,
        state: inout TransferState
    ) throws -> URL? {
        let name = source.lastPathComponent
        let taken = folder.appending(path: name)
        guard FileNaming.itemExists(taken) else {
            try place(source, at: taken, size: size, state: &state)
            return taken
        }
        let isProtected = state.sources.contains { TransferRules.isOrContains(taken, $0) }
        switch state.resolutions[source] {
        case .skip:
            return nil
        case .merge where !isProtected && TransferRules.isFolder(source) && TransferRules.isFolder(taken):
            try merge(source, into: taken, state: &state)
            return taken
        case .replace where !isProtected && !holdsCreated(taken, state):
            try replace(taken, with: source, forever: false, size: size, state: &state)
            return taken
        case .replaceForever where !isProtected && !holdsCreated(taken, state):
            try replace(taken, with: source, forever: true, size: size, state: &state)
            return taken
        default:
            let free = FileNaming.availableURL(for: name, in: folder, isDirectory: Self.isDirectory(source))
            try place(source, at: free, size: size, state: &state)
            return free
        }
    }

    private func holdsCreated(_ item: URL, _ state: TransferState) -> Bool {
        state.created.contains {
            TransferRules.isOrContains(item, $0) || TransferRules.isOrContains($0, item)
        }
    }

    /// Copies or moves an item to a free place.
    private func place(_ source: URL, at destination: URL, size: Int64?, state: inout TransferState) throws {
        let files = FileManager.default
        let monitor = state.copier.monitor
        if monitor.isCancelled { throw ItemCopier.Cancelled() }
        if state.isMove, isSameVolume(source, destination.deletingLastPathComponent()) {
            monitor.report(doneBytes: state.doneBytes, currentName: source.lastPathComponent)
            try files.moveItem(at: source, to: destination)
        } else {
            let size = size ?? state.copier.size(of: source)
            try state.copier.copy(source, to: destination, base: state.doneBytes, size: size)
            state.doneBytes += size
            // The original goes only once the whole copy is there.
            if state.isMove { try files.removeItem(at: source) }
        }
        state.created.append(destination)
        state.journal.append(
            state.isMove ? .moveExact([FileMove(from: destination, to: source)]) : .trash([destination])
        )
    }

    private func replace(
        _ destination: URL,
        with source: URL,
        forever: Bool,
        size: Int64?,
        state: inout TransferState
    ) throws {
        let files = FileManager.default
        let monitor = state.copier.monitor
        let folder = destination.deletingLastPathComponent()
        let direct = state.isMove && isSameVolume(source, folder)

        // What has to be copied is copied next to the old item first.
        var incoming = source
        let temporary = folder.appending(path: ".betterfinder-new-\(UUID().uuidString)")
        defer { if !direct { try? files.removeItem(at: temporary) } }
        if !direct {
            let size = size ?? state.copier.size(of: source)
            try state.copier.copy(source, to: temporary, base: state.doneBytes, size: size)
            state.doneBytes += size
            incoming = temporary
            // A share mounted twice shows one file under two paths: moving it
            // "over" itself would end by removing the only copy.
            let seenFromSource = source.deletingLastPathComponent().appending(path: temporary.lastPathComponent)
            if state.isMove, FileNaming.itemExists(seenFromSource) { throw SameFolderTwice() }
        }
        // The last moment to stop: from here on the old item moves.
        if monitor.isCancelled { throw ItemCopier.Cancelled() }

        var trashed: URL?
        var aside: URL?
        do {
            trashed = try trashItem(destination)
        } catch {
            guard forever else {
                let cocoa = error as NSError
                if cocoa.domain == NSCocoaErrorDomain, cocoa.code == NSFeatureUnsupportedError {
                    throw ReplaceNeedsTrash()
                }
                throw error
            }
            let hidden = folder.appending(path: ".betterfinder-old-\(UUID().uuidString)")
            try files.moveItem(at: destination, to: hidden)
            aside = hidden
        }
        do {
            try files.moveItem(at: incoming, to: destination)
        } catch {
            if let old = trashed ?? aside {
                let back = FileNaming.availableURL(
                    for: destination.lastPathComponent, in: folder, isDirectory: Self.isDirectory(old)
                )
                try? files.moveItem(at: old, to: back)
            }
            throw error
        }
        // Only now that the new item is in place.
        if let aside { try? files.removeItem(at: aside) }
        if state.isMove, !direct { try files.removeItem(at: source) }

        state.created.append(destination)
        // What was deleted for good cannot come back: undoing would only
        // take the new item away.
        guard let trashed else { return }
        state.journal.append(.moveExact([FileMove(from: trashed, to: destination)]))
        state.journal.append(
            state.isMove ? .moveExact([FileMove(from: destination, to: source)]) : .trash([destination])
        )
    }

    private func merge(_ source: URL, into destination: URL, state: inout TransferState) throws {
        for child in try TransferRules.children(of: source) {
            if state.copier.monitor.isCancelled { throw ItemCopier.Cancelled() }
            let existing = destination.appending(path: child.lastPathComponent)
            if FileNaming.itemExists(existing) {
                // The Finder's own notes about a folder: the target keeps its.
                if child.lastPathComponent == ".DS_Store" { continue }
                if TransferRules.isFolder(child), TransferRules.isFolder(existing) {
                    try merge(child, into: existing, state: &state)
                    continue
                }
            }
            _ = try transferItem(child, into: destination, size: nil, state: &state)
        }
        guard state.isMove else { return }
        if (try? TransferRules.children(of: source))?.map(\.lastPathComponent) == [".DS_Store"] {
            try? FileManager.default.removeItem(at: source.appending(path: ".DS_Store"))
        }
        // `rmdir` refuses a folder that still holds something.
        if rmdir(source.path) == 0 {
            state.journal.append(.makeFolder(source))
        }
    }

    /// The operation that takes back the changes of a journal, last first.
    static func undo(from journal: [FileOperation]) -> FileOperation? {
        var steps: [FileOperation] = []
        for step in journal.reversed() {
            switch (steps.last, step) {
            case (.moveExact(let earlier), .moveExact(let next)):
                steps[steps.count - 1] = .moveExact(earlier + next)
            case (.trash(let earlier), .trash(let next)):
                steps[steps.count - 1] = .trash(earlier + next)
            default:
                steps.append(step)
            }
        }
        return steps.count > 1 ? .sequence(steps) : steps.first
    }

    // MARK: - Steps of an undo

    func sequence(_ operations: [FileOperation]) -> FileOperationOutcome {
        var inverses: [FileOperation] = []
        var affected: [URL] = []
        var failure: FileOperationFailure?
        let moves = operations.flatMap { operation -> [FileMove] in
            if case .moveExact(let moves) = operation { return moves }
            return []
        }
        if let gone = Self.missing(in: moves) { return FileOperationOutcome(failure: gone) }
        for operation in operations {
            let outcome = execute(operation)
            affected += outcome.affected
            if let inverse = outcome.undo { inverses.append(inverse) }
            if let stopped = outcome.failure {
                failure = stopped
                break
            }
        }
        return FileOperationOutcome(affected: affected, undo: Self.undo(from: inverses), failure: failure)
    }

    /// The failure to report when an item to move back no longer exists, the
    /// Trash having been emptied for instance. Only "no such file" counts:
    /// macOS may refuse to look into the Trash.
    static func missing(in moves: [FileMove]) -> FileOperationFailure? {
        for move in moves {
            var info = stat()
            if lstat(move.from.path, &info) != 0, errno == ENOENT {
                return FileOperationFailure(
                    reason: .system("« \(move.to.lastPathComponent) » n'est plus là où il avait été mis (corbeille vidée ?). Rien n'a été modifié."),
                    url: move.from,
                    remaining: moves.map(\.from)
                )
            }
        }
        return nil
    }

    func makeFolder(_ url: URL) -> FileOperationOutcome {
        if Self.isDirectory(URL(filePath: url.path)) { return FileOperationOutcome() }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            return FileOperationOutcome(affected: [url], undo: .removeEmptyFolder(url))
        } catch {
            return FileOperationOutcome(failure: Self.failure(error, url: url, remaining: []))
        }
    }

    func removeEmptyFolder(_ url: URL) -> FileOperationOutcome {
        rmdir(url.path) == 0 ? FileOperationOutcome(undo: .makeFolder(url)) : FileOperationOutcome()
    }
}
