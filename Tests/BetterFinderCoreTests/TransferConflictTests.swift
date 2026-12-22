import Foundation
import Testing
@testable import BetterFinderCore

/// Replacing, merging and skipping: where a mistake would destroy files.
@Suite struct TransferConflictTests {
    private let files = FileManager.default
    private let root: URL

    init() throws {
        root = files.temporaryDirectory
            .appending(path: "BetterFinderConflictTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        for folder in ["Source", "Target", "Trash"] {
            try files.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true)
        }
    }

    private var source: URL { root.appending(path: "Source") }
    private var target: URL { root.appending(path: "Target") }

    private func cleanUp() { try? files.removeItem(at: root) }

    private func write(_ text: String, _ path: String) throws {
        let url = root.appending(path: path)
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func text(_ path: String) -> String? {
        try? String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    /// Every file under a folder, with its content: hidden ones included, so
    /// that a temporary file left behind shows.
    private func tree(_ folder: String) -> [String: String] {
        let base = root.appending(path: folder).path
        var result: [String: String] = [:]
        for path in (try? files.subpathsOfDirectory(atPath: base)) ?? [] {
            var isDirectory: ObjCBool = false
            _ = files.fileExists(atPath: base + "/" + path, isDirectory: &isDirectory)
            result[path] = isDirectory.boolValue ? "/" : text(folder + "/" + path) ?? "?"
        }
        return result
    }

    private var executor: FileOperationExecutor {
        var executor = FileOperationExecutor()
        let trash = root.appending(path: "Trash")
        executor.trashItem = { url in
            let destination = trash.appending(path: UUID().uuidString + "-" + url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        return executor
    }

    private var withoutTrash: FileOperationExecutor {
        var executor = FileOperationExecutor()
        executor.trashItem = { _ in throw NSError(domain: NSCocoaErrorDomain, code: NSFeatureUnsupportedError) }
        return executor
    }

    private func answers(_ pairs: [(String, ConflictResolution)]) -> ConflictResolutions {
        var resolutions = ConflictResolutions()
        for (path, resolution) in pairs { resolutions[root.appending(path: path)] = resolution }
        return resolutions
    }

    private func transfer(
        _ paths: [String], isMove: Bool, _ resolutions: ConflictResolutions
    ) -> FileOperation {
        let urls = paths.map { root.appending(path: $0) }
        return isMove
            ? .move(sources: urls, to: target, resolutions: resolutions)
            : .copy(sources: urls, to: target, resolutions: resolutions)
    }

    // MARK: - Replace

    @Test(arguments: [(false, false), (true, false), (true, true)])
    func replacingCanBeUndoneAndRedone(isMove: Bool, acrossVolumes: Bool) throws {
        defer { cleanUp() }
        try write("new", "Source/a.txt")
        try write("old", "Target/a.txt")
        var executor = executor
        if acrossVolumes { executor.isSameVolume = { _, _ in false } }

        let outcome = executor.execute(transfer(["Source/a.txt"], isMove: isMove, answers([("Source/a.txt", .replace)])))
        #expect(outcome.failure == nil)
        #expect(tree("Target") == ["a.txt": "new"])
        #expect((text("Source/a.txt") == nil) == isMove)

        let undone = executor.execute(try #require(outcome.undo))
        #expect(undone.failure == nil)
        #expect(tree("Target") == ["a.txt": "old"])
        #expect(text("Source/a.txt") == "new")

        _ = executor.execute(try #require(undone.undo))
        #expect(tree("Target") == ["a.txt": "new"])
    }

    @Test func aReplacementThatCannotBeCopiedLeavesTheOldItem() throws {
        defer {
            try? files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: source.appending(path: "Dir/a").path)
            cleanUp()
        }
        try write("new", "Source/Dir/a")
        try write("old", "Target/Dir/b")
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: source.appending(path: "Dir/a").path)

        let outcome = executor.execute(transfer(["Source/Dir"], isMove: false, answers([("Source/Dir", .replace)])))

        #expect(outcome.failure != nil)
        #expect(outcome.undo == nil)
        #expect(tree("Target") == ["Dir": "/", "Dir/b": "old"])
    }

    @Test func aCancelledReplacementLeavesTheOldItem() throws {
        defer { cleanUp() }
        try write("new", "Source/a.txt")
        try write("old", "Target/a.txt")
        let monitor = TransferMonitor()
        monitor.cancel()

        let outcome = executor.execute(
            transfer(["Source/a.txt"], isMove: false, answers([("Source/a.txt", .replace)])), monitor: monitor)

        #expect(outcome.isCancelled)
        #expect(tree("Target") == ["a.txt": "old"])
    }

    @Test(arguments: [false, true])
    func withoutATrashNothingIsReplacedUnlessSaidSo(isMove: Bool) throws {
        defer { cleanUp() }
        try write("new", "Source/a.txt")
        try write("old", "Target/a.txt")

        let refused = withoutTrash.execute(transfer(["Source/a.txt"], isMove: isMove, answers([("Source/a.txt", .replace)])))
        #expect(refused.failure?.reason == .replaceNeedsTrash)
        #expect(tree("Target") == ["a.txt": "old"])
        #expect(text("Source/a.txt") == "new")

        let forced = withoutTrash.execute(
            transfer(["Source/a.txt"], isMove: isMove, answers([("Source/a.txt", .replaceForever)])))
        #expect(forced.failure == nil)
        #expect(forced.undo == nil)
        #expect(tree("Target") == ["a.txt": "new"])
    }

    @Test func twoSourcesOfTheSameNameNeverReplaceEachOther() throws {
        defer { cleanUp() }
        try write("one", "Source/One/a.txt")
        try write("two", "Source/Two/a.txt")

        _ = executor.execute(transfer(
            ["Source/One/a.txt", "Source/Two/a.txt"], isMove: true,
            answers([("Source/One/a.txt", .replace), ("Source/Two/a.txt", .replace)])))

        #expect(tree("Target") == ["a.txt": "one", "a (2).txt": "two"])
    }

    @Test func whatHoldsASourceIsNeverReplaced() throws {
        defer { cleanUp() }
        try write("inside", "Target/A/A/file")
        let inner = target.appending(path: "A/A")
        var resolutions = ConflictResolutions()
        resolutions[inner] = .replace

        let outcome = executor.execute(.move(sources: [inner], to: target, resolutions: resolutions))

        #expect(outcome.failure == nil)
        #expect(text("Target/A (2)/file") == "inside")
        #expect(tree("Trash").isEmpty)
    }

    @Test func skippingLeavesBothAsTheyWere() throws {
        defer { cleanUp() }
        try write("new", "Source/a.txt")
        try write("old", "Target/a.txt")

        let outcome = executor.execute(transfer(["Source/a.txt"], isMove: true, answers([("Source/a.txt", .skip)])))

        #expect(outcome.undo == nil)
        #expect(tree("Target") == ["a.txt": "old"])
        #expect(text("Source/a.txt") == "new")
    }

    // MARK: - Merge

    private func twoFolders() throws {
        try write("new", "Source/Dir/same.txt")
        try write("added", "Source/Dir/added.txt")
        try write("deep", "Source/Dir/Sub/deep.txt")
        try write("old", "Target/Dir/same.txt")
        try write("kept", "Target/Dir/kept.txt")
        try write("other", "Target/Dir/Sub/other.txt")
    }

    @Test(arguments: [(false, false), (true, false), (true, true)])
    func mergingKeepsWhatOnlyTheTargetHasAndUndoesExactly(isMove: Bool, acrossVolumes: Bool) throws {
        defer { cleanUp() }
        try twoFolders()
        let (sourceBefore, targetBefore) = (tree("Source"), tree("Target"))
        var executor = executor
        if acrossVolumes { executor.isSameVolume = { _, _ in false } }

        let outcome = executor.execute(transfer(
            ["Source/Dir"], isMove: isMove,
            answers([("Source/Dir", .merge), ("Source/Dir/same.txt", .replace)])))

        #expect(outcome.failure == nil)
        #expect(tree("Target") == [
            "Dir": "/", "Dir/same.txt": "new", "Dir/added.txt": "added", "Dir/kept.txt": "kept",
            "Dir/Sub": "/", "Dir/Sub/deep.txt": "deep", "Dir/Sub/other.txt": "other",
        ])
        #expect(tree("Source") == (isMove ? [:] : sourceBefore))

        let undone = executor.execute(try #require(outcome.undo))
        #expect(undone.failure == nil)
        #expect(tree("Source") == sourceBefore)
        #expect(tree("Target") == targetBefore)
    }

    @Test func aSkippedItemStaysInItsSourceFolder() throws {
        defer { cleanUp() }
        try twoFolders()

        _ = executor.execute(transfer(
            ["Source/Dir"], isMove: true,
            answers([("Source/Dir", .merge), ("Source/Dir/same.txt", .skip)])))

        #expect(tree("Source") == ["Dir": "/", "Dir/same.txt": "new"])
        #expect(text("Target/Dir/same.txt") == "old")
    }

    @Test func aMergedFileWithoutAnAnswerGetsANumber() throws {
        defer { cleanUp() }
        try twoFolders()

        _ = executor.execute(transfer(["Source/Dir"], isMove: false, answers([("Source/Dir", .merge)])))

        #expect(text("Target/Dir/same.txt") == "old")
        #expect(text("Target/Dir/same (2).txt") == "new")
    }

    @Test func whatAnEarlierSourcePutInPlaceIsNotReplacedFromBelow() throws {
        defer { cleanUp() }
        try write("one", "Source/One/foo/x")
        try write("two", "Source/Two/foo/x")

        _ = withoutTrash.execute(transfer(
            ["Source/One/foo", "Source/Two/foo"], isMove: true,
            answers([
                ("Source/One/foo", .replaceForever), ("Source/Two/foo", .merge),
                ("Source/Two/foo/x", .replaceForever),
            ])))

        #expect(tree("Target") == ["foo": "/", "foo/x": "one", "foo/x (2)": "two"])
    }

    @Test func anUnreadableFolderFailsTheMerge() throws {
        defer {
            try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: source.appending(path: "Dir").path)
            cleanUp()
        }
        try write("new", "Source/Dir/a")
        try write("old", "Target/Dir/b")
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: source.appending(path: "Dir").path)

        let outcome = executor.execute(transfer(["Source/Dir"], isMove: false, answers([("Source/Dir", .merge)])))

        #expect(outcome.failure != nil)
    }

    @Test func undoingAfterTheTrashWasEmptiedTouchesNothing() throws {
        defer { cleanUp() }
        try write("new", "Source/a.txt")
        try write("old", "Target/a.txt")
        let outcome = executor.execute(transfer(["Source/a.txt"], isMove: false, answers([("Source/a.txt", .replace)])))
        try files.removeItem(at: root.appending(path: "Trash"))

        let undone = executor.execute(try #require(outcome.undo))

        #expect(undone.failure != nil)
        #expect(tree("Target") == ["a.txt": "new"])
    }

    @Test func aTrashThatDoesNotSayWhereLeavesNothingToUndo() throws {
        defer { cleanUp() }
        try write("new", "Source/a.txt")
        try write("old", "Target/a.txt")
        var executor = executor
        executor.trashItem = { url in
            try FileManager.default.removeItem(at: url)
            return nil
        }

        let outcome = executor.execute(transfer(["Source/a.txt"], isMove: false, answers([("Source/a.txt", .replace)])))

        #expect(outcome.undo == nil)
        #expect(tree("Target") == ["a.txt": "new"])
    }

    // MARK: - Finding and asking

    @Test func findsConflictsAndWhatCanBeAnswered() throws {
        defer { cleanUp() }
        try write("new", "Source/a.txt")
        try write("new", "Source/App.app/x")
        try write("new", "Source/Dir/inner")
        try write("new", "Source/free")
        try write("old", "Target/a.txt")
        try write("old", "Target/App.app/x")
        try write("old", "Target/Dir/inner")
        let sources = ["a.txt", "App.app", "Dir", "free"].map { source.appending(path: $0) }

        let conflicts = ConflictScanner.conflicts(of: sources, into: target, hasTrash: true)

        #expect(conflicts.map(\.kind) == [.files, .files, .folders])
        #expect(conflicts.last?.allowed == [.replace, .merge, .keepBoth, .skip])
        #expect(ConflictScanner.conflicts(of: sources, into: source, hasTrash: true).isEmpty)
        let nested = ConflictScanner.conflicts(
            merging: sources[2], into: target.appending(path: "Dir"), sources: sources, hasTrash: false)
        #expect(nested.map(\.allowed) == [[.replaceForever, .keepBoth, .skip]])
    }

    @Test func aBrokenLinkIsATakenName() throws {
        defer { cleanUp() }
        try write("new", "Source/a.txt")
        try files.createSymbolicLink(
            atPath: target.appending(path: "a.txt").path, withDestinationPath: "/nowhere")

        let conflicts = ConflictScanner.conflicts(
            of: [source.appending(path: "a.txt")], into: target, hasTrash: true)

        #expect(conflicts.count == 1)
    }

    @Test func anAnswerForAllFilesLeavesFoldersToBeAsked() throws {
        defer { cleanUp() }
        for name in ["a", "b"] {
            try write("new", "Source/\(name)")
            try write("old", "Target/\(name)")
        }
        try write("new", "Source/Dir/c")
        try write("old", "Target/Dir/c")
        let sources = ["a", "Dir", "b"].map { source.appending(path: $0) }
        var queue = ConflictQueue(ConflictScanner.conflicts(of: sources, into: target, hasTrash: true))

        #expect(queue.answer(.replace, applyToAll: true).isEmpty)
        #expect(queue.current?.kind == .folders)
        #expect(queue.resolutions[sources[2]] == .replace)
        #expect(queue.resolutions[sources[1]] == nil)

        let merged = queue.answer(.merge, applyToAll: false)
        #expect(merged.count == 1)
        queue.insert(ConflictScanner.conflicts(
            merging: sources[1], into: target.appending(path: "Dir"), sources: sources, hasTrash: true))
        // The earlier answer for files covers the one found inside.
        #expect(queue.current == nil)
        #expect(queue.resolutions[source.appending(path: "Dir/c")] == .replace)
    }
}
