import Foundation
import Testing

@testable import BetterFinderCore

struct FolderCustomIconTests {
    @Test func readsASymbolAndAnEmoji() {
        #expect(FolderCustomIcon(data: Data(#"{"sym":"briefcase.fill"}"#.utf8)) == .symbol("briefcase.fill"))
        #expect(FolderCustomIcon(data: Data(#"{"emoji":"🎓"}"#.utf8)) == .emoji("🎓"))
        #expect(FolderCustomIcon(data: Data("{}".utf8)) == nil)
        #expect(FolderCustomIcon(data: Data("not json".utf8)) == nil)
    }

    @Test func readsTheAttributeOfAFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(FolderCustomIcon.of(folder) == nil)

        let value = Array(#"{"sym":"star"}"#.utf8)
        #expect(setxattr(folder.path(percentEncoded: false), FolderCustomIcon.attribute, value, value.count, 0, 0) == 0)
        #expect(FolderCustomIcon.of(folder) == .symbol("star"))
    }
}
