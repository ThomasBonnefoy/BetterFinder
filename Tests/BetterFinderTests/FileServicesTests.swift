import AppKit
import Testing
@testable import BetterFinder

@MainActor
struct FileServicesTests {
    private let file = URL(fileURLWithPath: "/Applications/Safari.app")

    @Test func aSelectionCanBeSentButNothingReceived() {
        #expect(FileServices.accepts(send: .fileURL, return: nil, selection: [file]))
        #expect(!FileServices.accepts(send: .fileURL, return: nil, selection: []))
        #expect(!FileServices.accepts(send: .fileURL, return: .string, selection: [file]))
        #expect(!FileServices.accepts(send: .string, return: nil, selection: [file]))
    }

    @Test func theServiceReadsTheSelectedFiles() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        #expect(FileServices.write([file], to: pasteboard))
        let read = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL]
        #expect(read?.map(\.path) == [file.path])
    }
}
