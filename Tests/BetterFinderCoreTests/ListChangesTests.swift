import Foundation
import Testing
@testable import BetterFinderCore

@Suite struct ListChangesTests {
    /// A file whose date tells it from the others, like on a real disk.
    private func file(_ name: String, date: Double? = nil, size: Int64 = 1) -> FileItem {
        let stamp = date ?? Double(name.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) } % 1_000_000)
        return FileItem(
            url: URL(filePath: "/folder/\(name)"), name: name, isDirectory: false,
            size: size, modificationDate: Date(timeIntervalSince1970: stamp)
        )
    }

    private func files(_ names: String) -> [FileItem] {
        names.map { file(String($0)) }
    }

    /// Does the steps on the old list, the way a table does, and answers the
    /// list they give.
    private func replay(_ changes: ListChanges, from old: [FileItem], to new: [FileItem]) -> [String] {
        // A row keeps the name it had; a new one takes its name at the end.
        var rows: [String?] = old.map(\.name)
        for step in changes.steps {
            switch step {
            case .remove(let index): rows.remove(at: index)
            case .insert(let index): rows.insert(nil, at: index)
            case .move(let from, let to): rows.insert(rows.remove(at: from), at: to)
            }
        }
        return rows.enumerated().map { $1 ?? new[$0].name }
    }

    private func expectReplay(_ old: [FileItem], _ new: [FileItem], sourceLocation: SourceLocation = #_sourceLocation) throws {
        let changes = try #require(ListChanges(from: old, to: new), sourceLocation: sourceLocation)
        #expect(replay(changes, from: old, to: new) == new.map(\.name), sourceLocation: sourceLocation)
    }

    @Test func sameListsHaveNoChange() throws {
        let changes = try #require(ListChanges(from: files("abc"), to: files("abc")))
        #expect(changes.count == 0)
        #expect(changes.updated.isEmpty)
        #expect(changes.steps.isEmpty)
    }

    @Test func emptyLists() throws {
        #expect(try #require(ListChanges(from: [], to: [])).steps.isEmpty)
        #expect(try #require(ListChanges(from: [], to: files("ab"))).inserted == [0, 1])
        #expect(try #require(ListChanges(from: files("ab"), to: [])).removed == [0, 1])
    }

    @Test func anItemGoneIsRemoved() throws {
        let changes = try #require(ListChanges(from: files("abcd"), to: files("acd")))
        #expect(changes.removed == [1])
        #expect(changes.steps == [.remove(1)])
    }

    @Test func aNewItemIsInserted() throws {
        let changes = try #require(ListChanges(from: files("acd"), to: files("abcd")))
        #expect(changes.inserted == [1])
        #expect(changes.steps == [.insert(1)])
    }

    @Test func oneItemThatChangesPlaceIsTheOnlyOneToMove() throws {
        let changes = try #require(ListChanges(from: files("abcdef"), to: files("acdebf")))
        #expect(changes.moved == [.init(from: 1, to: 4)])
        #expect(changes.steps == [.move(from: 1, to: 4)])
    }

    @Test func aReversedSortReplays() throws {
        try expectReplay(files("abcdefgh"), files("hgfedcba"))
    }

    @Test func aRenamedItemMoves() throws {
        let old = [file("a", date: 1), file("b", date: 2), file("c", date: 3)]
        let new = [file("b", date: 2), file("c", date: 3), file("z", date: 1)]
        let changes = try #require(ListChanges(from: old, to: new))
        #expect(changes.removed.isEmpty)
        #expect(changes.inserted.isEmpty)
        #expect(changes.moved == [.init(from: 0, to: 2)])
        #expect(changes.updated == [2])
    }

    @Test func aFileRenamedInPlaceIsOnlyDrawnAgain() throws {
        let changes = try #require(ListChanges(from: [file("a", date: 1), file("c", date: 3)], to: [file("b", date: 1), file("c", date: 3)]))
        #expect(changes.count == 0)
        #expect(changes.updated == [0])
    }

    @Test func filesThatLookAlikeAreNotTakenForARename() throws {
        let old = [file("a", date: 1), file("b", date: 1)]
        let new = [file("x", date: 1), file("y", date: 1)]
        let changes = try #require(ListChanges(from: old, to: new))
        #expect(changes.removed == [0, 1])
        #expect(changes.inserted == [0, 1])
    }

    @Test func aNewSizeIsAnUpdate() throws {
        let changes = try #require(ListChanges(from: [file("a", size: 1)], to: [file("a", size: 2)]))
        #expect(changes.count == 0)
        #expect(changes.updated == [0])
    }

    @Test func theSameItemTwiceIsRefused() {
        #expect(ListChanges(from: files("aa"), to: files("a")) == nil)
        #expect(ListChanges(from: files("a"), to: files("aa")) == nil)
    }

    @Test func anyMixOfChangesReplays() throws {
        var random = SystemRandomNumberGenerator()
        let alphabet = "abcdefghijklmnopqrstuvwxyz"
        for _ in 0..<500 {
            let old = String(alphabet.shuffled(using: &random).prefix(Int.random(in: 0...26, using: &random)))
            let new = String(alphabet.shuffled(using: &random).prefix(Int.random(in: 0...26, using: &random)))
            try expectReplay(files(old), files(new))
        }
    }
}
