import Foundation
import Testing
@testable import BetterFinderCore

@Suite struct FinderTrashTests {
    private let files = FileManager.default
    private let trash: URL

    /// A folder standing for the Trash, with a.txt, .hidden and .DS_Store.
    init() throws {
        trash = files.temporaryDirectory
            .appending(path: "BetterFinderFinderTrashTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: trash, withIntermediateDirectories: true)
        for name in ["a.txt", ".hidden", ".DS_Store"] {
            try Data().write(to: trash.appending(path: name))
        }
    }

    private func cleanUp() { try? files.removeItem(at: trash) }

    private var all: [URL] { [trash.appending(path: "a.txt"), trash.appending(path: ".hidden")] }

    @Test func theScriptChecksTheTrashBeforeEmptyingIt() throws {
        let check = try #require(FinderTrash.scriptLines.firstIndex { $0.contains("count of items of trash") })
        let empty = try #require(FinderTrash.scriptLines.firstIndex { $0 == "empty trash" })
        #expect(check < empty)
    }

    @Test func theFinderIsAskedWhenTheTrashHoldsNothingElse() async {
        defer { cleanUp() }
        final class Box: @unchecked Sendable { var paths: [String] = [] }
        let box = Box()
        let failure = await FinderTrash.empty(of: all, trash: trash) { paths in
            box.paths = paths
            return .init(status: 0, message: "")
        }
        #expect(failure == nil)
        #expect(box.paths == all.map(\.path))
    }

    @Test func theFinderIsNotAskedWhenTheTrashHoldsMore() async {
        defer { cleanUp() }
        let failure = await FinderTrash.empty(of: [all[0]], trash: trash) { _ in
            Issue.record("The script must not run")
            return .init(status: 0, message: "")
        }
        #expect(failure == .holdsMore)
    }

    @Test func theFinderIsNotAskedWhenTheTrashCannotBeRead() async {
        cleanUp()
        let failure = await FinderTrash.empty(of: all, trash: trash) { _ in
            Issue.record("The script must not run")
            return .init(status: 0, message: "")
        }
        #expect(failure == .holdsMore)
    }

    @Test func givingUpInTheFinderIsNotAnError() {
        defer { cleanUp() }
        #expect(FinderTrash.failure(from: .init(status: 1, message: "execution error: User canceled. (-128)\n")) == nil)
    }

    @Test func theOtherAnswersOfTheScriptAreRecognised() {
        defer { cleanUp() }
        #expect(FinderTrash.failure(from: .init(status: 0, message: "")) == nil)
        #expect(FinderTrash.failure(from: .init(status: 1, message: "holds more (9001)")) == .holdsMore)
        #expect(FinderTrash.failure(from: .init(status: 1, message: "Not authorized (-1743)")) == .notAllowed)
        #expect(FinderTrash.failure(from: .init(status: 1, message: "Oops")) == .failed("Oops"))
        #expect(FinderTrash.failure(from: .init(status: 1, message: "")) == .failed("Le Finder n'a pas pu vider la corbeille."))
    }
}
