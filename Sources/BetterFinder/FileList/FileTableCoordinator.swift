import AppKit
import BetterFinderCore

/// Data source and delegate of the file table. Keeps the AppKit table in
/// sync with the SwiftUI state, in both directions, and handles what only
/// AppKit can do well: keys, the context menu and in-place renaming.
@MainActor
final class FileTableCoordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate,
    NSTextFieldDelegate, FileListHost, IconLocating {
    let model: BrowserModel

    private weak var table: FileTable?
    private var folder: URL?
    private var items: [FileItem] = []
    private var isLocalVolume = true
    private var cutURLs: Set<URL> = []
    private var gitStates: [String: GitFileState] = [:]
    private var showsExtensions = true
    /// The order the rows are in. The table's own changes as soon as a column
    /// title is clicked, before the rows.
    private var sort: FileSort?
    private var focusRequests = 0
    private var hasAppliedFirstState = false
    private var handledRenameRequest: Int?
    /// True while the table is being updated from the SwiftUI state, so that
    /// the resulting delegate calls are not reported back as user actions.
    private var isSyncing = false

    /// The item whose name is being edited, if any.
    private var renamingURL: URL?
    /// Last state received. While a name is being edited the table is left
    /// alone (reloading it would close the editor); this is applied after.
    private var latestState: FileTableView.State?
    /// True between a change of the files and the start of their movement.
    private var isSlideScheduled = false
    /// What decides whether the next items slide into place.
    private var changePolicy = ListChangePolicy()
    /// True while the table still shows the folder one just left. It then
    /// takes no click, no key and no drop.
    var isHoldingPage: Bool { changePolicy.isHoldingPage }

    private var contextMenu: FileContextMenu?

    init(model: BrowserModel) {
        self.model = model
    }

    func attach(to table: FileTable) {
        self.table = table
        table.coordinator = self
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(rowDoubleClicked)
        table.registerForDraggedTypes([.fileURL])
        // Out of the window the Finder and others get a copy; inside, a move.
        table.setDraggingSourceOperationMask([.copy, .move, .generic], forLocal: true)
        table.setDraggingSourceOperationMask([.copy, .generic], forLocal: false)

        let contextMenu = FileContextMenu(
            model: model,
            target: { [weak self] in self?.prepareContextMenu() ?? .background },
            rename: { [weak self] in self?.beginRenameOfSelection() },
            quickLook: { [weak self] in self?.toggleQuickLook() }
        )
        self.contextMenu = contextMenu
        table.menu = contextMenu.makeMenu()
        model.filesOpened = { [weak self] in self?.showOpening(of: $0) }
    }

    // MARK: - File list host

    var selectedFileItems: [FileItem] {
        guard let table, !isHoldingPage else { return [] }
        return selectedItems(in: table)
    }

    func beginRenameOfSelection() {
        guard let table, table.selectedRowIndexes.count == 1 else { return }
        beginRename(row: table.selectedRow)
    }

    func toggleQuickLook() {
        table?.toggleQuickLook()
    }

    // MARK: - State from SwiftUI

    func update(_ state: FileTableView.State) {
        latestState = state
        guard renamingURL == nil, !isSlideScheduled else { return }
        guard slides(to: state), state.items != items else {
            apply(state)
            return
        }
        // The window draws the rest of this change first, toolbar included.
        // Started now, the movement would be half over by its first image.
        isSlideScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isSlideScheduled = false
            if self.renamingURL == nil, let latest = self.latestState { self.apply(latest) }
        }
    }

    /// Whether the rows slide to the places they have in `state`, like in the
    /// Finder's list.
    private func slides(to state: FileTableView.State) -> Bool {
        changePolicy.isSameList(state, folderChanged: state.folder != folder)
            // Sorted another way, the Finder's list changes at once.
            && state.sort == sort
            // A new folder is named at once: its row must not be on the move.
            && state.renameRequest.map { $0.id == handledRenameRequest } ?? true
            && !Motion.isReduced
    }

    private func apply(_ state: FileTableView.State) {
        guard let table else { return }
        let folderChanged = state.folder != folder
        let holds = changePolicy.holdsPage(for: state, folderChanged: folderChanged, isEmpty: items.isEmpty) {
            [weak self] in
            // Slow folder: the page empties after all.
            guard let self, let latest = self.latestState, self.renamingURL == nil else { return }
            self.apply(latest)
        }
        guard !holds else { return }
        isSyncing = true
        defer { isSyncing = false }

        let slides = slides(to: state)
        folder = state.folder
        sort = state.sort
        changePolicy.didShow(state)
        let looksChanged = state.cutURLs != cutURLs || state.isLocalVolume != isLocalVolume
            || state.gitStates != gitStates || state.showsExtensions != showsExtensions
        cutURLs = state.cutURLs
        gitStates = state.gitStates
        showsExtensions = state.showsExtensions
        isLocalVolume = state.isLocalVolume
        if state.items != items {
            let old = items
            items = state.items
            if slides, let changes = ListChanges(from: old, to: items), changes.count <= Motion.mostFiles {
                slide(changes, in: table)
                if looksChanged { refreshRows(of: table) }
            } else {
                table.reloadData()
            }
        } else if looksChanged {
            refreshRows(of: table)
        }
        if folderChanged, !items.isEmpty {
            table.enclosingScrollView?.scrollToTop()
        }

        let wanted = IndexSet(items.indices.filter { state.selection.contains(items[$0].url) })
        if wanted != table.selectedRowIndexes {
            table.selectRowIndexes(wanted, byExtendingSelection: false)
            if let first = wanted.first {
                table.scrollRowToVisible(first)
            }
        }

        let sortKey = FileColumn(sortKey: state.sort.key).rawValue
        let current = table.sortDescriptors.first
        if current?.key != sortKey || current?.ascending != state.sort.ascending {
            table.sortDescriptors = [NSSortDescriptor(key: sortKey, ascending: state.sort.ascending)]
        }

        if !hasAppliedFirstState {
            hasAppliedFirstState = true
            focusRequests = state.focusRequests
            // A request older than this table is not for it.
            handledRenameRequest = state.renameRequest?.id
            takeFocus(fittingColumns: true)
        } else if state.focusRequests != focusRequests {
            focusRequests = state.focusRequests
            takeFocus(fittingColumns: false)
        }

        if let request = state.renameRequest, request.id != handledRenameRequest {
            handledRenameRequest = request.id
            // Once the table has laid out the rows it was just given.
            DispatchQueue.main.async { [weak self] in
                self?.beginRename(of: request.url)
            }
        }
    }

    /// Name of the file at a position, for the tests.
    func name(at index: Int) -> String { items.indices.contains(index) ? items[index].name : "?" }

    /// Moves the rows to their new places.
    private func slide(_ changes: ListChanges, in table: NSTableView) {
        Motion.animate(changes.count == 0 ? 0 : Motion.files) {
            table.beginUpdates()
            for step in changes.steps {
                switch step {
                case .remove(let row): table.removeRows(at: [row], withAnimation: .slideUp)
                case .insert(let row): table.insertRows(at: [row], withAnimation: .slideDown)
                case .move(let from, let to): table.moveRow(at: from, to: to)
                }
            }
            table.endUpdates()
        }
        for row in changes.updated { refreshRow(row, of: table) }
    }

    /// Draws again what the rows on screen say, without replacing them: they
    /// would blink, and lose the thumbnails already made.
    private func refreshRows(of table: NSTableView) {
        table.enumerateAvailableRowViews { _, row in
            self.refreshRow(row, of: table)
        }
    }

    private func refreshRow(_ row: Int, of table: NSTableView) {
        guard items.indices.contains(row) else { return }
        for column in 0..<table.numberOfColumns {
            (table.view(atColumn: column, row: row, makeIfNecessary: false) as? FileCellView).map {
                configure($0, with: items[row])
            }
        }
    }

    private func configure(_ cell: FileCellView, with item: FileItem) {
        cell.configure(
            with: item,
            isLocalVolume: isLocalVolume,
            isCut: cutURLs.contains(item.url),
            gitState: gitStates[item.url.path],
            showsExtension: showsExtensions
        )
    }

    private func takeFocus(fittingColumns: Bool) {
        // The window may not be ready during the first update.
        DispatchQueue.main.async { [weak table] in
            guard let table, let window = table.window else { return }
            if fittingColumns {
                // Saved column widths may not match the window any more:
                // without this, a few extra points show a horizontal scroller.
                table.sizeToFit()
            }
            window.makeFirstResponder(table)
        }
    }

    // MARK: - Data source

    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    // MARK: - Delegate

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn,
              let column = FileColumn(rawValue: tableColumn.identifier.rawValue),
              items.indices.contains(row)
        else { return nil }

        let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? FileCellView
            ?? FileCellView(column: column)
        configure(cell, with: items[row])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isSyncing, let table else { return }
        model.selection = Set(selectedItems(in: table).map(\.url))
        table.refreshQuickLook()
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard !isSyncing,
              let descriptor = tableView.sortDescriptors.first,
              let key = descriptor.key,
              let column = FileColumn(rawValue: key)
        else { return }
        model.setSort(FileSort(key: column.sortKey, ascending: descriptor.ascending))
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        items.indices.contains(row) ? items[row].name : nil
    }

    private func selectedItems(in table: NSTableView) -> [FileItem] {
        table.selectedRowIndexes.compactMap { items.indices.contains($0) ? items[$0] : nil }
    }

    // MARK: - Drag and drop

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard items.indices.contains(row) else { return nil }
        return items[row].url as NSURL
    }

    /// The folder a drop at this position lands in: the folder under the
    /// pointer, else the one shown.
    private func dropTarget(row: Int, operation: NSTableView.DropOperation) -> URL? {
        if operation == .on, items.indices.contains(row), items[row].isBrowsable {
            return items[row].url
        }
        return model.canDropIntoCurrentFolder ? folder : nil
    }

    private func droppedURLs(_ info: any NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
    }

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: any NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation operation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard !isHoldingPage,
              let target = dropTarget(row: row, operation: operation),
              let mode = BrowserModel.dropMode(for: droppedURLs(info), into: target)
        else { return [] }
        // Highlight the folder under the pointer, else the whole list.
        if target == folder {
            tableView.setDropRow(-1, dropOperation: .on)
        } else {
            tableView.setDropRow(row, dropOperation: .on)
        }
        return mode == .copy ? .copy : .move
    }

    func tableView(
        _ tableView: NSTableView,
        acceptDrop info: any NSDraggingInfo,
        row: Int,
        dropOperation operation: NSTableView.DropOperation
    ) -> Bool {
        guard !isHoldingPage, let target = dropTarget(row: row, operation: operation) else { return false }
        return model.drop(droppedURLs(info), into: target)
    }

    // MARK: - Mouse

    @objc private func rowDoubleClicked() {
        guard let table else { return }
        let row = table.clickedRow
        guard items.indices.contains(row) else { return }
        // Like in the Finder, Command opens a folder in a new tab.
        if NSApp.currentEvent?.modifierFlags.contains(.command) == true, items[row].isBrowsable {
            model.openInNewTab(items[row].url)
            return
        }
        if table.selectedRowIndexes.contains(row) {
            model.open(selectedItems(in: table))
        } else {
            model.open([items[row]])
        }
    }

    /// A click of the wheel on a folder.
    func openInNewTab(row: Int) {
        guard items.indices.contains(row), items[row].isBrowsable else { return }
        model.openInNewTab(items[row].url)
    }

    // MARK: - Keyboard

    func handleKey(_ event: NSEvent) -> Bool {
        FileListKeys.handle(event, host: self) || isHoldingPage
    }

    func iconSpot(of url: URL) -> IconSpot? {
        guard let table, let row = items.firstIndex(where: { $0.url == url }) else { return nil }
        let column = table.column(withIdentifier: FileColumn.name.identifier)
        guard column >= 0 else { return nil }
        return IconSpot((table.view(atColumn: column, row: row, makeIfNecessary: false) as? FileCellView)?.imageView)
    }

    // MARK: - Renaming in place

    private func beginRename(of url: URL) {
        guard let row = items.firstIndex(where: { $0.url == url }) else { return }
        beginRename(row: row)
    }

    private func beginRename(row: Int) {
        guard let table, renamingURL == nil, items.indices.contains(row), let window = table.window else { return }
        let column = table.column(withIdentifier: FileColumn.name.identifier)
        guard column >= 0 else { return }
        table.scrollRowToVisible(row)
        guard let cell = table.view(atColumn: column, row: row, makeIfNecessary: true) as? FileCellView,
              let field = cell.textField
        else { return }

        let item = items[row]
        // Folders are listed under their localized name ("Bureau"): what is
        // edited is the real name on disk.
        let realName = item.url.lastPathComponent
        let name = FileNaming.displayName(realName, isDirectory: item.isBrowsable, showsExtension: showsExtensions)
        renamingURL = item.url
        cell.beginEditing(name: name)
        field.delegate = self
        guard window.makeFirstResponder(field) else {
            finishRename(field)
            return
        }
        // Like Explorer: select the name, leave the extension alone.
        let base = showsExtensions ? FileNaming.split(name, isDirectory: item.isBrowsable).base : name
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: (base as NSString).length)
    }

    /// Puts the cell and the table back to normal after an edit.
    private func finishRename(_ field: NSTextField) {
        renamingURL = nil
        field.delegate = nil
        (field.superview as? FileCellView)?.endEditing()
        if let table {
            // Shows the listed name again until the folder is reloaded.
            let row = table.row(for: field)
            let column = table.column(withIdentifier: FileColumn.name.identifier)
            if row >= 0, column >= 0 {
                table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
            }
        }
        if let latestState {
            apply(latestState)
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, let url = renamingURL else { return }
        let typed = field.stringValue
        let movement = notification.userInfo?["NSTextMovement"] as? Int
        finishRename(field)
        if movement == NSTextMovement.return.rawValue {
            // Enter validated the name: give the keyboard back to the list.
            // Otherwise the user clicked somewhere else, which keeps focus.
            table?.window?.makeFirstResponder(table)
        }
        let original = url.lastPathComponent
        let isFolder = items.first { $0.url == url }?.isBrowsable ?? false
        model.rename(url, to: FileNaming.renamedName(
            typed: typed, original: original, isDirectory: isFolder, showsExtension: showsExtensions
        ))
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)),
              renamingURL != nil,
              let field = control as? NSTextField
        else { return false }
        // Escape: drop the edit without renaming.
        field.abortEditing()
        finishRename(field)
        table?.window?.makeFirstResponder(table)
        return true
    }

    // MARK: - Context menu

    /// Like Explorer, a right-click on an unselected item selects it; one on
    /// the empty space selects nothing.
    private func prepareContextMenu() -> FileContextMenu.Target {
        guard let table else { return .background }
        let row = table.clickedRow
        if items.indices.contains(row) {
            if !table.selectedRowIndexes.contains(row) {
                table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
            return .items(count: table.selectedRowIndexes.count)
        }
        table.deselectAll(nil)
        return .background
    }
}
