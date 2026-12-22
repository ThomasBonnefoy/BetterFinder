import AppKit
import Testing
@testable import BetterFinder

/// Files are dropped on folders by the list and the grid: no view inside a
/// cell may take the drag for itself.
@MainActor
@Suite struct FileDropTargetTests {
    private func draggedTypes(in view: NSView) -> [NSPasteboard.PasteboardType] {
        view.registeredDraggedTypes + view.subviews.flatMap { draggedTypes(in: $0) }
    }

    @Test func nothingInATableCellTakesDrags() {
        let cell = FileCellView(column: .name)
        #expect(draggedTypes(in: cell).isEmpty)
    }

    @Test func nothingInAGridItemTakesDrags() {
        let item = FileIconItem()
        item.loadView()
        #expect(draggedTypes(in: item.view).isEmpty)
    }
}
