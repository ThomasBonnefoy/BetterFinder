import AppKit
import Foundation
import Testing
@testable import BetterFinder
import BetterFinderCore

@MainActor
@Suite(.serialized) struct BrowserModelTrashTests {
    private let files = FileManager.default
    private let root: URL
    private let pasteboard: NSPasteboard
    private let clipboard: FileClipboard
    private let undoManager = UndoManager()

    /// root/Folder/{a.txt, b.txt}, and root/FakeTrash/{old.txt, .DS_Store}
    /// standing for the Trash.
    init() throws {
        let base = files.temporaryDirectory
            .appending(path: "BetterFinderTrashModelTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: base.appending(path: "Folder"), withIntermediateDirectories: true)
        try files.createDirectory(at: base.appending(path: "FakeTrash"), withIntermediateDirectories: true)
        try Data("a".utf8).write(to: base.appending(path: "Folder/a.txt"))
        try Data("b".utf8).write(to: base.appending(path: "Folder/b.txt"))
        try Data("old".utf8).write(to: base.appending(path: "FakeTrash/old.txt"))
        try Data().write(to: base.appending(path: "FakeTrash/.DS_Store"))
        root = BrowserModel.normalized(base)
        pasteboard = NSPasteboard(name: NSPasteboard.Name("betterfinder-trash-tests-\(UUID().uuidString)"))
        clipboard = FileClipboard(pasteboard: pasteboard)
    }

    private var folder: URL { root.appending(path: "Folder") }
    private var fakeTrash: URL { root.appending(path: "FakeTrash") }

    private func cleanUp() {
        try? files.removeItem(at: root)
        pasteboard.releaseGlobally()
    }

    private func model(at start: URL) async throws -> BrowserModel {
        let model = BrowserModel(start: start, clipboard: clipboard, trash: fakeTrash)
        model.undoManager = undoManager
        model.executor = .trashing(into: fakeTrash)
        model.start()
        for _ in 0..<500 {
            if model.state != .loading, model.pendingLoads == 0 { return model }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("The folder did not finish loading")
        return model
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("The expected state never came")
    }

    @Test func knowsWhenItIsInTheTrash() async throws {
        defer { cleanUp() }
        let model = try await model(at: fakeTrash)
        #expect(model.isOnTrash)
        #expect(model.isInTrash)
        #expect(model.title == "Corbeille")

        let other = try await self.model(at: folder)
        #expect(!other.isOnTrash)
        #expect(!other.isInTrash)
        other.showTrash()
        #expect(other.isOnTrash)
        #expect(other.title == "Corbeille")
    }

    @Test func nothingIsPastedOrCreatedInTheTrash() async throws {
        defer { cleanUp() }
        clipboard.copy([folder.appending(path: "a.txt")])
        let model = try await model(at: fakeTrash)
        #expect(!model.canPaste)
        model.paste()
        model.newFolder()
        model.newTextFile()
        try await Task.sleep(for: .milliseconds(200))
        let names = ((try? files.contentsOfDirectory(atPath: fakeTrash.path)) ?? []).sorted()
        #expect(names == [".DS_Store", "old.txt"])
    }

    @Test func deletingInTheTrashAsksForConfirmationInsteadOfTrashingAgain() async throws {
        defer { cleanUp() }
        let model = try await model(at: fakeTrash)
        let old = try #require(model.items.first { $0.name == "old.txt" })
        model.selection = [old.url]
        model.trashSelection()
        #expect(model.deleteConfirmation?.urls == [old.url])
        #expect(model.deleteConfirmation?.emptiesTrash == false)
        // Still there: nothing was moved.
        #expect(files.fileExists(atPath: old.url.path))
    }

    @Test func emptyingTheTrashAsksThenDeletesEverythingButTheStoreFile() async throws {
        defer { cleanUp() }
        let model = try await model(at: folder)
        model.askToEmptyTrash()
        try await waitFor { model.deleteConfirmation != nil }
        let confirmation = try #require(model.deleteConfirmation)
        #expect(confirmation.emptiesTrash)
        #expect(confirmation.urls.map(\.lastPathComponent) == ["old.txt"])
        #expect(files.fileExists(atPath: fakeTrash.appending(path: "old.txt").path))

        model.deletePermanently(confirmation.urls)
        try await waitFor { !files.fileExists(atPath: fakeTrash.appending(path: "old.txt").path) }
        #expect(!files.fileExists(atPath: fakeTrash.appending(path: "old.txt").path))
    }

    /// The Dock shows a full Trash as soon as it holds a hidden item: a list
    /// that leaves it out would call the Trash empty.
    @Test func hiddenItemsAreAlwaysListedInTheTrash() async throws {
        defer { cleanUp() }
        try files.removeItem(at: fakeTrash.appending(path: "old.txt"))
        try files.createDirectory(at: fakeTrash.appending(path: ".hidden"), withIntermediateDirectories: true)
        try Data().write(to: folder.appending(path: ".hidden.txt"))

        let model = try await model(at: fakeTrash)
        model.setShowHidden(false)
        #expect(model.items.map(\.url.lastPathComponent) == [".hidden"])

        let other = try await self.model(at: folder)
        other.setShowHidden(false)
        #expect(other.items.map(\.url.lastPathComponent).sorted() == ["a.txt", "b.txt"])
    }

    @Test func emptyingAnEmptyTrashSaysSo() async throws {
        defer { cleanUp() }
        try files.removeItem(at: fakeTrash.appending(path: "old.txt"))
        let model = try await model(at: folder)
        model.askToEmptyTrash()
        try await waitFor { model.alert != nil }
        #expect(model.alert?.title == "La corbeille est vide")
        #expect(model.deleteConfirmation == nil)
    }

    @Test func anUnreadableTrashIsReportedNotIgnored() async throws {
        defer { cleanUp() }
        try files.removeItem(at: fakeTrash)
        let model = try await model(at: folder)
        model.askToEmptyTrash()
        try await waitFor { model.alert != nil }
        #expect(model.alert?.title == "La corbeille est illisible")
    }

    @Test func droppingOnTheTrashPutsFilesInIt() async throws {
        defer { cleanUp() }
        let model = try await model(at: folder)
        let a = folder.appending(path: "a.txt")
        // Only a drop on the Trash itself goes to it.
        #expect(model.drop([a], into: fakeTrash, mode: .move))
        try await waitFor { !files.fileExists(atPath: a.path) }
        #expect(!files.fileExists(atPath: a.path))
        let trashed = try files.contentsOfDirectory(atPath: fakeTrash.path)
        #expect(trashed.contains { $0.hasSuffix("-a.txt") })

        undoManager.undo()
        try await waitFor { files.fileExists(atPath: a.path) }
        #expect(files.fileExists(atPath: a.path))
    }

    @Test func whatIsAlreadyInTheTrashIsNotDroppedOnIt() async throws {
        defer { cleanUp() }
        let model = try await model(at: folder)
        let old = fakeTrash.appending(path: "old.txt")
        #expect(!model.drop([old], into: fakeTrash, mode: .move))
        #expect(files.fileExists(atPath: old.path))
    }

    // MARK: - Put back

    @Test func putsTheSelectionBackThroughTheFinderScript() async throws {
        defer { cleanUp() }
        let model = try await model(at: fakeTrash)
        final class Box: @unchecked Sendable { var paths: [String] = [] }
        let box = Box()
        model.putBackRunner = { paths in
            box.paths = paths
            return .init(status: 0, message: "")
        }
        model.selection = [fakeTrash.appending(path: "old.txt")]
        #expect(model.canRestoreSelection)

        model.restoreSelection()
        try await waitFor { model.activity == nil && !box.paths.isEmpty }

        #expect(box.paths == [fakeTrash.appending(path: "old.txt").path])
        #expect(model.alert == nil)
    }

    @Test func aRefusedAutomationExplainsWhatToDo() async throws {
        defer { cleanUp() }
        let model = try await model(at: fakeTrash)
        model.putBackRunner = { _ in .init(status: 1, message: "Not authorized to send Apple events (-1743)") }
        model.selection = [fakeTrash.appending(path: "old.txt")]

        model.restoreSelection()
        try await waitFor { model.alert != nil }

        #expect(model.alert?.message.contains("Automatisation") == true)
    }

    @Test func nothingCanBePutBackOutsideTheTrash() async throws {
        defer { cleanUp() }
        let model = try await model(at: folder)
        model.selection = [folder.appending(path: "a.txt")]
        #expect(!model.canRestoreSelection)
    }
}
