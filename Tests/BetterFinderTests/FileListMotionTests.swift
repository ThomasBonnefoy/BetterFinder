import AppKit
import BetterFinderCore
import Testing
@testable import BetterFinder

/// The details list and the icons, fed with real changes in a window that is
/// never shown: AppKit throws when the moves it is given do not add up.
@MainActor
@Suite struct FileListMotionTests {
    private static let folder = URL(filePath: "/folder")

    private func file(_ name: String, date: Double? = nil) -> FileItem {
        FileItem(
            url: Self.folder.appending(path: name, directoryHint: .notDirectory), name: name, isDirectory: false, size: 1,
            modificationDate: Date(timeIntervalSince1970: date ?? Double(name.unicodeScalars.first!.value))
        )
    }

    private func state(
        _ names: String, in folder: URL = folder, selecting selection: String = "", isLoading: Bool = false,
        keepsPage: Bool = true
    ) -> FileTableView.State {
        FileTableView.State(
            folder: folder,
            items: names.map { file(String($0)) },
            selection: Set(selection.map { file(String($0)).url }),
            sort: FileSort(), isLocalVolume: false, focusRequests: 0, cutURLs: [],
            isLoading: isLoading, keepsPageWhileLoading: keepsPage
        )
    }

    /// One of the two views, with what it shows.
    private struct Subject {
        let update: (FileTableView.State) -> Void
        let names: () -> String
        let selected: () -> String
        let isHolding: () -> Bool
        let window: NSWindow
    }

    private func window(_ content: NSView) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = content
        return window
    }

    private func subjects() -> [Subject] {
        let model = BrowserModel(start: FileManager.default.temporaryDirectory)

        let table = FileTable()
        for column in FileColumn.allCases { table.addTableColumn(NSTableColumn(identifier: column.identifier)) }
        let tableScroll = NSScrollView()
        tableScroll.documentView = table
        let tableCoordinator = FileTableCoordinator(model: model)
        let tableWindow = window(tableScroll)
        tableCoordinator.attach(to: table)

        let collection = FileCollectionView()
        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 96, height: 96)
        collection.collectionViewLayout = layout
        collection.isSelectable = true
        collection.allowsMultipleSelection = true
        collection.register(FileIconItem.self, forItemWithIdentifier: FileIconItem.identifier)
        let iconScroll = NSScrollView()
        iconScroll.documentView = collection
        let iconCoordinator = FileIconsCoordinator(model: model)
        let iconWindow = window(iconScroll)
        iconCoordinator.attach(to: collection)

        return [
            Subject(
                update: { tableCoordinator.update($0); tableWindow.layoutIfNeeded() },
                names: {
                    (0..<table.numberOfRows).map {
                        (table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? FileCellView)?.textField?.stringValue ?? "?"
                    }.joined()
                },
                selected: { table.selectedRowIndexes.map { tableCoordinator.name(at: $0) }.joined() },
                isHolding: { tableCoordinator.isHoldingPage },
                window: tableWindow
            ),
            Subject(
                update: { iconCoordinator.update($0); iconWindow.layoutIfNeeded() },
                names: {
                    (0..<collection.numberOfItems(inSection: 0)).map {
                        (collection.item(at: IndexPath(item: $0, section: 0)) as? FileIconItem)?.nameField.stringValue ?? "?"
                    }.joined()
                },
                selected: { collection.selectionIndexPaths.sorted().map { iconCoordinator.name(at: $0.item) }.joined() },
                isHolding: { iconCoordinator.isHoldingPage },
                window: iconWindow
            ),
        ]
    }

    /// Lets the movements end.
    private func settle(_ seconds: Double = 0.4) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    @Test func filesComeGoAndChangePlace() async {
        for subject in subjects() {
            subject.update(state("abcdef"))
            #expect(subject.names() == "abcdef")
            for names in ["acdef", "abcdef", "fedcba", "fxba", "", "abc"] {
                subject.update(state(names))
                await settle()
                #expect(subject.names() == names)
            }
        }
    }

    @Test func changesThatOverlapEndUpRight() async {
        for subject in subjects() {
            subject.update(state("abcdefgh"))
            for names in ["bcdefgh", "cdefgh", "hgfedc", "hgfedcz", "az"] {
                subject.update(state(names))
                await settle(0.03)
            }
            await settle()
            #expect(subject.names() == "az")
        }
    }

    @Test func theSelectionFollowsTheFiles() async {
        for subject in subjects() {
            subject.update(state("abcdef", selecting: "be"))
            #expect(subject.selected() == "be")
            subject.update(state("fedcba", selecting: "be"))
            await settle()
            #expect(subject.selected() == "eb")
            subject.update(state("fdcba", selecting: "b"))
            await settle()
            #expect(subject.selected() == "b")
        }
    }

    @Test func theFolderOneLeavesStaysForAnInstant() async {
        let other = URL(filePath: "/other")
        for subject in subjects() {
            subject.update(state("abc"))
            subject.update(state("", in: other, isLoading: true))
            #expect(subject.isHolding())
            #expect(subject.names() == "abc")
            subject.update(state("xy", in: other))
            #expect(!subject.isHolding())
            #expect(subject.names() == "xy")
        }
    }

    @Test func aSlowFolderEmptiesThePage() async {
        for subject in subjects() {
            subject.update(state("abc"))
            subject.update(state("", in: URL(filePath: "/other"), isLoading: true))
            #expect(subject.isHolding())
            // The other tests share the main thread: it may take a while.
            for _ in 0..<200 where subject.isHolding() { await settle(0.02) }
            #expect(!subject.isHolding())
            #expect(subject.names() == "")
        }
    }

    @Test func aSwipeKeepsNothing() {
        for subject in subjects() {
            subject.update(state("abc"))
            subject.update(state("", in: URL(filePath: "/other"), isLoading: true, keepsPage: false))
            #expect(!subject.isHolding())
            #expect(subject.names() == "")
        }
    }
}
