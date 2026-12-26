import AppKit
import SwiftUI
import Testing
@testable import BetterFinder

/// The rows of the sidebar that can be moved also receive files. macOS asks a
/// single view about a drag, the one on top: a row with one drop zone for
/// files and another one for rows refuses half of what it should take.
@MainActor
@Suite struct SidebarDropTests {
    private func dropViews(in view: NSView) -> [NSView] {
        (view.registeredDraggedTypes.isEmpty ? [] : [view]) + view.subviews.flatMap { dropViews(in: $0) }
    }

    /// What the only drop zone of `row` answers to a drag of `content`.
    private func answer(of row: some View, to content: any NSPasteboardWriting) throws -> NSDragOperation {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 40),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: row)
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        let views = dropViews(in: host)
        #expect(views.count == 1)
        let view = try #require(views.last)

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.writeObjects([content])
        let frame = view.convert(view.bounds, to: nil)
        let drag = FakeDrag(board: board, location: NSPoint(x: frame.midX, y: frame.midY), window: window)
        defer { view.draggingExited(drag) }
        return view.draggingEntered(drag)
    }

    private var file: NSURL { URL(filePath: "/tmp/notes.txt") as NSURL }

    @Test func aFavoriteTakesFilesAndFavorites() throws {
        let folder = FileManager.default.temporaryDirectory
        let row = FavoriteRow(favorite: Favorite(url: folder), model: BrowserModel(start: folder))
        #expect(try answer(of: row, to: file) != [])
        #expect(try answer(of: row, to: "betterfinder-favorite:/tmp" as NSString) != [])
    }

    @Test func aSectionTitleTakesFilesAndSections() throws {
        let title = Text(verbatim: "Favoris").movableSection(.favorites, order: .constant("")) { _ in true }
        #expect(try answer(of: title, to: file) != [])
        #expect(try answer(of: title, to: SidebarSettings.sectionPayload(.drives) as NSString) != [])
    }

    @Test func aTitleWithNoUseForFilesRefusesThem() throws {
        let title = Text(verbatim: "Emplacements").movableSection(.places, order: .constant(""))
        #expect(try answer(of: title, to: file) == [])
        #expect(try answer(of: title, to: SidebarSettings.sectionPayload(.drives) as NSString) != [])
    }
}

private final class FakeDrag: NSObject, NSDraggingInfo {
    private let board: NSPasteboard
    private let location: NSPoint
    private let window: NSWindow

    init(board: NSPasteboard, location: NSPoint, window: NSWindow) {
        self.board = board
        self.location = location
        self.window = window
    }

    var draggingPasteboard: NSPasteboard { board }
    var draggingLocation: NSPoint { location }
    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .move, .generic] }
    var draggedImageLocation: NSPoint { location }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}
