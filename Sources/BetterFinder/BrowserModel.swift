import AppKit
import BetterFinderCore
import Observation

/// State of one browser window: where it is, what it shows, what is selected.
@MainActor
@Observable
final class BrowserModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    private(set) var history: NavigationHistory<BrowserLocation>
    /// Entries of the current folder, filtered and sorted for display.
    private(set) var items: [FileItem] = []
    private(set) var state: LoadState = .loading
    /// Whether the list may leave the folder one comes from on screen for the
    /// instant the next one takes to read. Not during a swipe: the page slid
    /// away, and would slide back in.
    @ObservationIgnored private(set) var keepsPageWhileLoading = true
    private(set) var isLocalVolume = true
    private(set) var sort = FileSort()
    private(set) var showHidden = AppSettings.showsHiddenFiles
    private(set) var isEditingAddress = false
    /// Incremented to ask the file list to take the keyboard focus.
    private(set) var listFocusRequests = 0
    /// Network drives, once the window has been given them.
    private(set) var driveMonitor: DriveMonitor?
    /// Set when the current folder is on a network drive that went offline:
    /// the drive's page is shown instead of a list that would never load.
    private(set) var blockedDrive: UUID?
    /// True when the current folder could not be read because macOS does not
    /// allow the app to (the Trash, for instance, before "Full Disk Access").
    private(set) var accessDenied = false
    var selection: Set<URL> = []
    /// The folder or disk whose tile is selected on the computer's overview.
    var computerSelection: URL?
    /// What Git says about the folder shown, when it is in a working tree
    /// on a local disk.
    private(set) var gitInfo: GitInfo?
    /// What the search field holds. A search looks for names in the current
    /// folder and all its sub-folders; it ends when the text is emptied or
    /// when the window goes elsewhere.
    var searchText = "" {
        didSet {
            if searchText != oldValue { startSearch() }
        }
    }
    /// True while the list shows search results instead of the folder.
    private(set) var isSearching = false
    /// True while a search is still looking.
    private(set) var isSearchRunning = false
    /// Incremented to ask the window to put the cursor in the search field.
    private(set) var searchFocusRequests = 0
    /// Incremented when the computer's overview is asked to refresh.
    private(set) var computerRefreshes = 0
    /// Non-nil while the "add or edit a network drive" sheet is open.
    var driveEditor: DriveEditorRequest?

    /// What a running file operation is doing ("Copie…"), for the status bar.
    private(set) var activity: String?
    /// Asks the file list to start renaming an item in place.
    private(set) var renameRequest: RenameRequest?
    /// An error to show to the user.
    var alert: OperationAlert?
    /// True while the sheet that composes the toolbar is open.
    var isCustomizingToolbar = false
    /// True while the preview pane is shown at the right of the list.
    /// Remembered between launches.
    var showsPreviewPane = AppSettings.showsPreviewPane {
        didSet {
            if showsPreviewPane != oldValue {
                UserDefaults.standard.set(showsPreviewPane, forKey: AppSettings.showsPreviewPaneKey)
            }
        }
    }
    /// False when the extensions of file names are hidden in the lists.
    /// Remembered between launches.
    var showsExtensions = AppSettings.showsExtensions {
        didSet {
            if showsExtensions != oldValue {
                UserDefaults.standard.set(showsExtensions, forKey: AppSettings.showsExtensionsKey)
            }
        }
    }
    /// How the folder's content is drawn. Remembered between launches.
    var viewMode = ViewMode.saved {
        didSet {
            if viewMode != oldValue { UserDefaults.standard.set(viewMode.rawValue, forKey: ViewMode.defaultsKey) }
        }
    }
    /// Items waiting for the user to confirm their permanent deletion.
    var deleteConfirmation: DeleteConfirmation?
    /// Copies and moves waiting for answers about names already taken. The
    /// first one is being asked about.
    private(set) var conflictPrompts: [ConflictPrompt] = []
    /// True while an operation is running or something is asked or told to the
    /// user: the window must not let go of its content, even closed.
    var needsItsWindow: Bool {
        activity != nil || alert != nil || deleteConfirmation != nil || !conflictPrompts.isEmpty
    }
    /// The window's undo manager, so that Edit > Undo covers file operations.
    @ObservationIgnored var undoManager: UndoManager?

    let clipboard: FileClipboard
    /// The user's Trash. A parameter of the model so that tests can use
    /// another folder.
    let trashURL: URL
    /// Folder tree of the sidebar. The tabs of the app share one.
    let sidebarTree: SidebarTreeModel
    /// Opens a folder, or the computer's overview, in a new tab. Set by the
    /// window.
    @ObservationIgnored var tabOpener: (@MainActor (BrowserLocation, URL?) -> Void)?

    /// Told of the files that were just opened in their app. Set by the view
    /// that lists them.
    @ObservationIgnored var filesOpened: (@MainActor ([URL]) -> Void)?

    /// Same as `tabOpener`, for a window of its own.
    @ObservationIgnored var windowOpener: (@MainActor (BrowserLocation, URL?) -> Void)?

    @ObservationIgnored private var allItems: [FileItem] = []
    @ObservationIgnored private var searchItems: [FileItem] = []
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration = 0
    /// Folder listings still running. A refresh keeps `state` at `.loaded`,
    /// so this is the only way to tell that the list is up to date.
    @ObservationIgnored private(set) var pendingLoads = 0
    @ObservationIgnored private var pendingSelection: Set<URL> = []
    @ObservationIgnored private var pendingRename: URL?
    @ObservationIgnored private var renameRequestCount = 0
    @ObservationIgnored private var runningOperations = 0
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private let watcher = DirectoryWatcher()
    /// Variables so that tests can act as if there were no Trash.
    @ObservationIgnored var executor = FileOperationExecutor()
    @ObservationIgnored var trashProbe: @Sendable (URL) -> Bool = { ConflictScanner.hasTrash(for: $0) }
    @ObservationIgnored private var volumesWithoutTrash: Set<String> = []
    /// Watches the `.git` folder: a commit, a checkout or a `git add` made
    /// elsewhere changes it without touching the folder shown.
    @ObservationIgnored private let gitWatcher = DirectoryWatcher()
    @ObservationIgnored private var gitWatchedRoot: URL?
    @ObservationIgnored private var gitGeneration = 0
    /// Git reads still running, for the tests.
    @ObservationIgnored private(set) var pendingGitReads = 0
    /// Undo entries of this window. The undo manager does not retain its
    /// targets, so they are kept alive here.
    @ObservationIgnored private var undoRecords: [UndoRecord] = []

    init(
        start: URL = FileManager.default.homeDirectoryForCurrentUser,
        clipboard: FileClipboard = .shared,
        sidebarTree: SidebarTreeModel = SidebarTreeModel(),
        trash: URL = TrashFolder.url
    ) {
        history = NavigationHistory(start: .folder(Self.normalized(start)))
        trashURL = Self.normalized(trash)
        self.clipboard = clipboard
        self.sidebarTree = sidebarTree
    }

    // MARK: - Location

    var location: BrowserLocation { history.current }

    /// The folder being shown, or `nil` on a network drive's page.
    var currentURL: URL? {
        if case .folder(let url) = location { return url }
        return nil
    }

    /// The network drive whose page replaces the file list, if any.
    var displayedDriveID: UUID? {
        if case .drive(let id) = location { return id }
        return blockedDrive
    }

    /// True on the Trash itself.
    var isOnTrash: Bool {
        currentURL.map { TrashFolder.isTrash($0, trash: trashURL) } ?? false
    }

    /// True in the Trash or in a folder that lies in it.
    var isInTrash: Bool {
        currentURL.map { TrashFolder.contains($0, trash: trashURL) } ?? false
    }

    /// Name of the computer's overview ("Ce PC" in Explorer).
    nonisolated static let computerName = "Ce Mac"

    /// True on the computer's overview.
    var isOnComputer: Bool { location == .computer }

    var title: String {
        switch location {
        case .computer:
            return Self.computerName
        case .folder(let url):
            if TrashFolder.isTrash(url, trash: trashURL) { return DisplayName.trash }
            return driveMonitor?.driveMounted(at: url)?.name ?? DisplayName.of(url)
        case .drive(let id):
            return driveMonitor?.drive(id)?.name ?? "Lecteur réseau"
        }
    }

    var canGoBack: Bool { history.canGoBack }
    var canGoForward: Bool { history.canGoForward }
    /// Every folder has something above it: the top of a disk leads to the
    /// computer's overview.
    var canGoUp: Bool { currentURL != nil }

    /// Gives the window its network drives. Called once, before `start`.
    func attach(_ monitor: DriveMonitor) {
        driveMonitor = monitor
        sidebarTree.isUnreachable = { [weak monitor] url in
            guard let monitor, let drive = monitor.drive(containing: url) else { return false }
            return monitor.status(of: drive.id) == .offline
        }
    }

    /// Loads the first folder. Called once, when the window appears.
    /// `folder` replaces the one given at creation: a tab is told what to
    /// show after its window has been created.
    func start(at folder: URL? = nil, selecting item: URL? = nil, onComputer: Bool = false) {
        guard !hasStarted else { return }
        hasStarted = true
        if onComputer {
            history = NavigationHistory(start: .computer)
        } else if let folder {
            history = NavigationHistory(start: .folder(Self.normalized(folder)))
            pendingSelection = item.map { [Self.normalized($0)] } ?? []
        }
        load(resetContent: true)
    }

    /// True while the window still shows the page it opened on and the user
    /// has not gone anywhere: a place asked from outside can take it over
    /// instead of opening a tab next to an empty window.
    var isUntouched: Bool {
        hasStarted && location == .computer && !canGoBack && !canGoForward
    }

    /// Shows what another app asked for (a folder, or an item in its folder).
    func show(_ request: OpenRequest) {
        navigate(to: request.folder, selecting: request.item.map(Self.normalized))
    }

    /// Shows what other apps asked for, where the settings say. Only one place
    /// fits in the current tab: the others get tabs.
    func show(_ requests: [OpenRequest], in target: ExternalOpenTarget) {
        var rest = requests[...]
        switch target {
        case .newWindow:
            for request in rest {
                windowOpener?(.folder(Self.normalized(request.folder)), request.item.map(Self.normalized))
            }
            return
        case .currentTab:
            if let first = rest.popFirst() { show(first) }
        case .newTab:
            if isUntouched, let first = rest.popFirst() { show(first) }
        }
        for request in rest {
            openInNewTab(request.folder, selecting: request.item)
        }
    }

    // MARK: - Tabs

    /// A new tab on the computer's overview (Ctrl+T in Explorer opens its
    /// home page).
    func newTab() {
        tabOpener?(AppSettings.opensOnComputer
            ? .computer
            : .folder(Self.normalized(FileManager.default.homeDirectoryForCurrentUser)), nil)
    }

    func openInNewTab(_ url: URL, selecting item: URL? = nil) {
        tabOpener?(.folder(Self.normalized(url)), item.map(Self.normalized))
    }

    /// True when the selection is made of folders only.
    var canOpenSelectionInNewTabs: Bool {
        let selected = selectedItems
        return !selected.isEmpty && selected.allSatisfy(\.isBrowsable)
    }

    /// Opens every selected folder in a tab of its own.
    func openSelectionInNewTabs() {
        guard canOpenSelectionInNewTabs else { return }
        for item in selectedItems {
            openInNewTab(item.url)
        }
    }

    func navigate(to url: URL, selecting itemToSelect: URL? = nil) {
        let target = BrowserLocation.folder(Self.normalized(url))
        endEditingAddress()
        guard target != location else {
            if let itemToSelect {
                // Showing a search result that is in this very folder.
                searchText = ""
                selection = [itemToSelect]
            }
            return
        }
        history.go(to: target)
        pendingSelection = itemToSelect.map { [$0] } ?? []
        load(resetContent: true)
    }

    func goBack(bySwipe: Bool = false) {
        let left = currentURL
        guard history.goBack() != nil else { return }
        // Like Explorer: coming back selects the folder we just left.
        if let left, let current = currentURL, left.deletingLastPathComponent().path == current.path {
            pendingSelection = [left]
        } else {
            pendingSelection = []
        }
        load(resetContent: true, keepsPage: !bySwipe)
    }

    func goForward(bySwipe: Bool = false) {
        guard history.goForward() != nil else { return }
        load(resetContent: true, keepsPage: !bySwipe)
    }

    func goUp() {
        guard canGoUp, let url = currentURL else { return }
        if BrowserLocation.isVolumeRoot(url) {
            // Like Explorer: above a disk is the computer, not a folder.
            showComputer()
        } else {
            navigate(to: url.deletingLastPathComponent(), selecting: url)
        }
    }

    /// Shows the computer's overview: main folders, disks, network drives.
    func showComputer() {
        endEditingAddress()
        guard location != .computer else { return }
        history.go(to: .computer)
        load(resetContent: true)
    }

    func showTrash() {
        navigate(to: trashURL)
    }

    func goHome() {
        navigate(to: FileManager.default.homeDirectoryForCurrentUser)
    }

    func reload() {
        // On a drive's page, "reload" means "try the drive again".
        if let id = displayedDriveID {
            Task { await connectDrive(id) }
            return
        }
        if isOnComputer {
            computerRefreshes += 1
            return
        }
        sidebarTree.reload()
        load(resetContent: false)
    }

    /// The current folder changed on disk.
    private func contentChanged() {
        guard displayedDriveID == nil else { return }
        load(resetContent: false)
    }

    // MARK: - Search

    /// Whether the search field applies to what the window shows.
    var canSearch: Bool { operationFolder != nil }

    func focusSearch() {
        guard canSearch else { return }
        searchFocusRequests += 1
    }

    /// The search field is done with: the keyboard goes back to the list.
    func endSearchEditing() {
        listFocusRequests += 1
    }

    /// (Re)starts the search for the current text, or ends it if the text is
    /// empty. The previous results stay on screen until the new ones come, so
    /// that the list does not flicker while typing.
    private func startSearch() {
        searchTask?.cancel()
        searchTask = nil

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let folder = operationFolder else {
            let wasSearching = isSearching
            isSearching = false
            isSearchRunning = false
            searchItems = []
            if wasSearching { applyFilterAndSort() }
            return
        }

        if !isSearching {
            isSearching = true
            searchItems = []
            selection = []
            applyFilterAndSort()
        }
        isSearchRunning = true

        let hidden = showHidden
        searchTask = Task {
            var found: [FileItem] = []
            for await batch in FolderSearch.results(in: folder, query: query, showHidden: hidden) {
                if Task.isCancelled { return }
                found += batch.map(Self.normalized)
                searchItems = found
                applyFilterAndSort()
            }
            if Task.isCancelled { return }
            searchItems = found
            isSearchRunning = false
            applyFilterAndSort()
        }
    }

    /// Goes to the folder that holds the selected search result.
    func showSelectionInItsFolder() {
        guard selection.count == 1, let url = selection.first else { return }
        navigate(to: url.deletingLastPathComponent(), selecting: url)
    }

    // MARK: - Ejecting

    /// Unmounts a volume and ejects its disk. A parameter so that tests do
    /// not eject anything.
    @ObservationIgnored var ejector: @Sendable (URL) async throws -> Void = { url in
        try await FileManager.default.unmountVolume(at: url, options: [.allPartitionsAndEjectDisk, .withoutUI])
    }

    func eject(_ volume: VolumeInfo) {
        runningOperations += 1
        activity = "Éjection de « \(volume.name) »…"
        // A preview of one of its files would keep the disk busy.
        if let current = currentURL, Self.isInside(current, volume.url) {
            selection = []
        }
        Task {
            var failure: Error?
            do {
                try await ejector(volume.url)
            } catch {
                failure = error
            }
            runningOperations -= 1
            if runningOperations == 0 { activity = nil }
            if let failure {
                alert = OperationAlert(
                    title: "Impossible d'éjecter « \(volume.name) »",
                    message: "Un fichier du disque est peut-être encore utilisé. \(failure.localizedDescription)"
                )
            } else {
                volumeWasUnmounted(volume.url)
            }
        }
    }

    /// A disk went away: a window showing one of its folders goes back to
    /// the computer's overview. Network drives have their own page.
    func volumeWasUnmounted(_ volume: URL) {
        let root = Self.normalized(volume)
        guard root.path != "/",
              let current = currentURL,
              Self.isInside(current, root),
              driveMonitor?.drive(containing: current) == nil
        else { return }
        showComputer()
    }

    // MARK: - Network drives

    /// Opens a network drive from the sidebar: its content when it is
    /// connected, otherwise its page, connecting it if its server answers.
    func openDrive(_ id: UUID) {
        guard let monitor = driveMonitor else { return }
        endEditingAddress()
        if case .mounted(let folder) = monitor.status(of: id) {
            navigate(to: folder)
            return
        }
        let target = BrowserLocation.drive(id)
        if target != location {
            history.go(to: target)
            load(resetContent: true)
        }
        guard monitor.status(of: id) != .connecting else { return }
        Task { await connectDrive(id) }
    }

    /// Checks the drive's server again and mounts the drive if it answers.
    func connectDrive(_ id: UUID) async {
        guard let monitor = driveMonitor else { return }
        await monitor.refresh()
        if monitor.status(of: id) == .available {
            await monitor.connect(id)
        }
        driveStatusesChanged()
    }

    /// Reacts to drives going online or offline. Called by the window
    /// whenever a drive status changes.
    func driveStatusesChanged() {
        guard let monitor = driveMonitor else { return }
        switch location {
        case .computer:
            break
        case .drive(let id):
            // The drive we were waiting for is connected: show its content.
            if case .mounted(let folder) = monitor.status(of: id) {
                history.replaceCurrent(with: .folder(Self.normalized(folder)))
                load(resetContent: true)
            }
        case .folder(let url):
            if let blocked = blockedDrive {
                if case .mounted = monitor.status(of: blocked) {
                    load(resetContent: true)
                }
            } else if let drive = monitor.drive(containing: url), monitor.status(of: drive.id) == .offline {
                load(resetContent: true)
            }
        }
    }

    // MARK: - Items

    var selectedItems: [FileItem] {
        items.filter { selection.contains($0.url) }
    }

    func open(_ itemsToOpen: [FileItem]) {
        if itemsToOpen.count == 1, let item = itemsToOpen.first, item.isBrowsable {
            navigate(to: item.url)
            return
        }
        let files = itemsToOpen.filter { !$0.isBrowsable }.map(\.url)
        for file in files {
            NSWorkspace.shared.open(file)
        }
        filesOpened?(files)
    }

    func openSelection() {
        open(selectedItems)
    }

    // MARK: - Properties

    /// Set to show the Properties sheet.
    var propertiesRequest: PropertiesRequest?

    /// What "Propriétés" describes: the selection, otherwise the folder
    /// shown.
    var propertiesTargets: [URL] {
        let selected = selectedItems.map(\.url)
        if !selected.isEmpty { return selected }
        return currentURL.map { [$0] } ?? []
    }

    func showProperties() {
        let urls = propertiesTargets
        guard !urls.isEmpty, displayedDriveID == nil, !isOnComputer else { return }
        propertiesRequest = PropertiesRequest(urls: urls)
    }

    // MARK: - Open with

    /// Finds applications and opens files with one. A property so that tests
    /// can replace it.
    @ObservationIgnored var openWith = OpenWith.live

    /// What "Ouvrir avec…" acts on: the selection, when it holds only files
    /// or only folders. The applications able to open one kind have nothing
    /// to do with the other.
    var itemsToOpenWith: [URL] {
        let selected = selectedItems
        guard let first = selected.first,
              selected.allSatisfy({ $0.isBrowsable == first.isBrowsable })
        else { return [] }
        return selected.map(\.url)
    }

    /// Applications that can open the selection: those of the first file.
    func applicationsForSelection() -> [OpenWithApp] {
        guard let first = itemsToOpenWith.first else { return [] }
        return openWith.applications(first)
    }

    /// Every installed application, for "Toutes les applications": the ones
    /// that can open the file are only some of them.
    func allApplications() -> [OpenWithApp] {
        openWith.allApplications()
    }

    func openSelection(with app: URL) {
        let items = itemsToOpenWith
        guard !items.isEmpty else { return }
        openWith.open(items, app)
    }

    /// Applications that can open the folder shown.
    func applicationsForCurrentFolder() -> [OpenWithApp] {
        currentURL.map(openWith.applications) ?? []
    }

    func openCurrentFolder(with app: URL) {
        guard let folder = currentURL else { return }
        openWith.open([folder], app)
    }

    /// Lets the user pick any application in /Applications, then opens the
    /// selection with it.
    func chooseApplicationToOpenSelection() {
        guard !itemsToOpenWith.isEmpty, let app = chooseApplication() else { return }
        openSelection(with: app)
    }

    func chooseApplicationToOpenCurrentFolder() {
        guard let app = chooseApplication() else { return }
        openCurrentFolder(with: app)
    }

    private func chooseApplication() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Ouvrir avec"
        panel.prompt = "Ouvrir"
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    func setSort(_ newSort: FileSort) {
        guard newSort != sort else { return }
        sort = newSort
        applyFilterAndSort()
    }

    func setShowHidden(_ show: Bool) {
        guard show != showHidden else { return }
        showHidden = show
        applyFilterAndSort()
        if isSearching { startSearch() }
    }

    // MARK: - File operations

    /// The folder file operations act on, or `nil` on a drive's page.
    private var operationFolder: URL? {
        displayedDriveID == nil ? currentURL : nil
    }

    /// Where files dropped on this window's tab go.
    var dropFolder: URL? { operationFolder }

    /// Whether files can be dropped on the list itself.
    var canDropIntoCurrentFolder: Bool {
        operationFolder != nil
    }

    var canPaste: Bool {
        operationFolder != nil && !isInTrash && clipboard.hasFiles
    }

    func copySelection() {
        let urls = selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        clipboard.copy(urls)
    }

    func cutSelection() {
        let urls = selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        clipboard.cut(urls)
    }

    /// Pastes into the current folder: a move after a cut, a copy otherwise.
    func paste() {
        guard let folder = operationFolder, !isInTrash else { return }
        let content = clipboard.contents()
        guard !content.urls.isEmpty else { return }
        if content.isCut {
            transfer(content.urls, to: folder, mode: .move) { [clipboard] in clipboard.clearCut() }
        } else {
            transfer(content.urls, to: folder, mode: .copy)
        }
    }

    /// What dropping `urls` on `folder` would do with the keys held now, or
    /// `nil` when the drop is refused.
    static func dropMode(for urls: [URL], into folder: URL) -> TransferMode? {
        let modifiers = NSEvent.modifierFlags
        return DropPlan.mode(
            for: urls,
            into: folder,
            copyRequested: modifiers.contains(.option),
            moveRequested: modifiers.contains(.command)
        )
    }

    /// Files dropped on a folder, from this window, another one or another app.
    @discardableResult
    func drop(_ urls: [URL], into folder: URL, mode: TransferMode) -> Bool {
        guard !urls.isEmpty else { return false }
        if TrashFolder.isTrash(folder, trash: trashURL) {
            // Dropped on the Trash: what is not there yet goes to it, and
            // can be put back with Undo.
            let outside = urls.filter { !TrashFolder.contains($0, trash: trashURL) }
            guard !outside.isEmpty else { return false }
            trash(outside)
            return true
        }
        transfer(urls, to: folder, mode: mode)
        return true
    }

    /// Drop on the sidebar or on a folder, with the keys held at that moment.
    @discardableResult
    func drop(_ urls: [URL], into folder: URL) -> Bool {
        guard let mode = Self.dropMode(for: urls, into: folder) else { return false }
        return drop(urls, into: folder, mode: mode)
    }

    func trashSelection() {
        let urls = selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        if isInTrash {
            // Already in the Trash: the only way out is to delete for good.
            askToDeleteSelection()
            return
        }
        trash(urls)
    }

    private func trash(_ urls: [URL]) {
        perform(.trash(urls), actionName: "la mise à la corbeille", activity: "Mise à la corbeille…")
    }

    /// Asks before emptying the Trash. Works from any page.
    func askToEmptyTrash() {
        let trash = trashURL
        Task {
            do {
                let urls = try await TrashFolder.contents(of: trash)
                if urls.isEmpty {
                    alert = OperationAlert(title: "La corbeille est vide", message: "Il n'y a rien à supprimer.")
                } else {
                    deleteConfirmation = DeleteConfirmation(urls: urls, becauseNoTrash: false, emptiesTrash: true)
                }
            } catch {
                alert = Self.trashAlert(for: error)
            }
        }
    }

    private static func trashAlert(for error: Error) -> OperationAlert {
        if TrashFolder.isPermissionDenied(error) {
            return OperationAlert(
                title: "BetterFinder ne peut pas lire la corbeille",
                message: "macOS protège la corbeille. Autorisez BetterFinder dans Réglages Système > Confidentialité et sécurité > Accès complet au disque, puis relancez l'app."
            )
        }
        return OperationAlert(title: "La corbeille est illisible", message: error.localizedDescription)
    }

    /// Asks before deleting the selection for good (Shift+Delete in Explorer).
    func askToDeleteSelection() {
        let urls = selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        deleteConfirmation = DeleteConfirmation(urls: urls, becauseNoTrash: false)
    }

    func deletePermanently(_ urls: [URL]) {
        perform(.delete(urls), actionName: "la suppression", activity: "Suppression…")
    }

    func rename(_ url: URL, to newName: String) {
        guard newName != url.lastPathComponent else { return }
        perform(.rename(url, to: newName), actionName: "le renommage", activity: "Renommage…")
    }

    /// Renames the selection: in place when it is one item, with the batch
    /// sheet when there are several.
    func renameSelection() {
        if selection.count > 1 {
            beginBatchRename()
            return
        }
        guard selection.count == 1, let url = selection.first else { return }
        renameRequestCount += 1
        renameRequest = RenameRequest(id: renameRequestCount, url: url)
    }

    /// Set to show the batch rename sheet.
    var batchRenameRequest: BatchRenameRequest?

    /// True when the selection can be renamed together: several items of
    /// one folder, which is not the Trash.
    var canBatchRename: Bool {
        selection.count > 1 && !isInTrash && operationFolder != nil
            && Set(selection.map { $0.deletingLastPathComponent().path }).count == 1
    }

    func beginBatchRename() {
        guard canBatchRename else { return }
        let selected = selectedItems
        guard let parent = selected.first?.url.deletingLastPathComponent() else { return }
        // Names that could clash: the whole folder, not only what is listed
        // (hidden files, or a search showing a part of it).
        let names = isSearching
            ? ((try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? [])
            : allItems.map(\.url.lastPathComponent)
        batchRenameRequest = BatchRenameRequest(
            items: selected.map { BatchRenameItem(url: $0.url, isDirectory: $0.isBrowsable) },
            namesInFolder: names
        )
    }

    func renameMany(_ moves: [FileMove]) {
        batchRenameRequest = nil
        guard !moves.isEmpty else { return }
        perform(.renameMany(moves), actionName: "le renommage", activity: "Renommage…")
    }

    func newFolder() {
        guard let folder = operationFolder, !isInTrash else { return }
        perform(
            .createFolder(in: folder, name: "Nouveau dossier"),
            actionName: "la création du dossier", activity: "Création…", renameCreated: true
        )
    }

    func newTextFile() {
        guard let folder = operationFolder, !isInTrash else { return }
        perform(
            .createFile(in: folder, name: "Nouveau document texte.txt"),
            actionName: "la création du document", activity: "Création…", renameCreated: true
        )
    }

    // MARK: - Put back

    /// Puts items back in the Trash's listing: replaced by tests.
    @ObservationIgnored var putBackRunner: TrashPutBack.Runner = TrashPutBack.osascript

    /// True when "Remettre" applies: the selection is at the top of the
    /// Trash (an item inside a trashed folder cannot be put back alone).
    var canRestoreSelection: Bool {
        isOnTrash && !selection.isEmpty
    }

    /// Puts the selected items of the Trash back where they came from.
    func restoreSelection() {
        guard canRestoreSelection else { return }
        let urls = selectedItems.map(\.url)
        runningOperations += 1
        activity = "Remise en place…"
        Task {
            let failure = await TrashPutBack.restore(urls, runner: putBackRunner)
            runningOperations -= 1
            if runningOperations == 0 { activity = nil }
            switch failure {
            case nil:
                break
            case .notAllowed:
                alert = OperationAlert(
                    title: "BetterFinder ne peut pas remettre les éléments",
                    message: "Pour remettre un élément à sa place, BetterFinder demande au Finder de le faire. Autorisez-le dans Réglages Système > Confidentialité et sécurité > Automatisation, en cochant Finder sous BetterFinder."
                )
            case .failed(let message):
                alert = OperationAlert(title: "Impossible de remettre l'élément", message: message)
            }
            load(resetContent: false)
        }
    }

    // MARK: - Compress

    /// True when the selection can be packed into a zip: not in the Trash,
    /// not on a drive's page.
    var canCompressSelection: Bool {
        guard operationFolder != nil, !isInTrash, !selection.isEmpty else { return false }
        // Search results can come from several folders; an archive needs one.
        return Set(selection.map { $0.deletingLastPathComponent().path }).count == 1
    }

    /// Packs the selection into a zip archive next to it (in the folder
    /// shown), then selects the archive.
    func compressSelection() {
        guard canCompressSelection, let folder = operationFolder else { return }
        let urls = selectedItems.map(\.url)
        perform(
            .compress(urls, in: folder, name: FileNaming.archiveName(for: urls.map(\.lastPathComponent))),
            actionName: "la compression", activity: "Compression…"
        )
    }

    /// Explorer's "Copy as path".
    func copyPathOfSelection() {
        let paths = selectedItems.map(\.url.path)
        guard !paths.isEmpty else { return }
        clipboard.copyText(paths.joined(separator: "\n"))
    }

    /// True when the selection holds folders that are not favorites yet.
    var canAddSelectionToFavorites: Bool {
        let folders = selectedItems.filter(\.isBrowsable)
        return !folders.isEmpty && folders.contains { !FavoriteStore.shared.contains($0.url) }
    }

    func addSelectionToFavorites() {
        FavoriteStore.shared.add(selectedItems.filter(\.isBrowsable).map(\.url))
    }

    func revealSelectionInFinder() {
        let urls = selectedItems.map(\.url)
        if urls.isEmpty, let folder = currentURL {
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }

    // MARK: - Terminal

    /// Opens folders in the user's terminal. A property so that tests can
    /// replace it.
    @ObservationIgnored var terminal = TerminalLauncher.live

    /// The folder shown, when a terminal can be opened in it: not on the
    /// computer's overview, a drive's page or in the Trash (macOS keeps
    /// its content out of reach).
    var terminalFolderHere: URL? {
        guard let folder = operationFolder, !isInTrash else { return nil }
        return folder
    }

    /// The folder "Ouvrir dans le terminal" acts on: the single selected
    /// folder, otherwise the folder shown.
    var terminalFolder: URL? {
        let selected = selectedItems
        if selected.count == 1, selected[0].isBrowsable, !isInTrash {
            return selected[0].url
        }
        return selected.isEmpty ? terminalFolderHere : nil
    }

    /// Opens a terminal window in `folder`, or in `terminalFolder`.
    func openInTerminal(_ folder: URL? = nil) {
        guard let folder = folder ?? terminalFolder else { return }
        terminal.open(folder) { [weak self] message in
            self?.alert = OperationAlert(title: "Impossible d'ouvrir le terminal", message: message)
        }
    }

    // MARK: - Copies and moves

    /// Looks for names already taken, asks about them, then copies or moves.
    private func transfer(
        _ urls: [URL],
        to folder: URL,
        mode: TransferMode,
        afterSuccess: (@MainActor () -> Void)? = nil
    ) {
        beginActivity("Vérification…")
        let probe = trashProbe
        let knownWithoutTrash = volumesWithoutTrash
        Task {
            // Away from the main thread: a network drive can be slow.
            let conflicts = await Task.detached {
                let hasTrash = !knownWithoutTrash.contains(Self.volume(of: folder)) && probe(folder)
                return (hasTrash, ConflictScanner.conflicts(of: urls, into: folder, hasTrash: hasTrash))
            }.value
            let prompt = ConflictPrompt(
                urls: urls, folder: folder, mode: mode, hasTrash: conflicts.0,
                queue: ConflictQueue(conflicts.1), afterSuccess: afterSuccess
            )
            // `start` counts its operation before this one stops counting.
            if conflicts.1.isEmpty {
                start(prompt)
            } else {
                conflictPrompts.append(prompt)
            }
            endActivity()
        }
    }

    /// Answers the question of the first prompt.
    func answerConflict(_ resolution: ConflictResolution, applyToAll: Bool) {
        guard var prompt = conflictPrompts.first, !prompt.isScanning else { return }
        let merged = prompt.queue.answer(resolution, applyToAll: applyToAll)
        guard !merged.isEmpty else {
            conflictPrompts[0] = prompt
            finishPromptIfAnswered()
            return
        }
        prompt.isScanning = true
        conflictPrompts[0] = prompt
        let (id, urls, hasTrash) = (prompt.id, prompt.urls, prompt.hasTrash)
        Task {
            let nested = await Task.detached {
                merged.flatMap {
                    ConflictScanner.conflicts(
                        merging: $0.source.url, into: $0.existing.url, sources: urls, hasTrash: hasTrash
                    )
                }
            }.value
            // Cancelled meanwhile.
            guard conflictPrompts.first?.id == id else { return }
            conflictPrompts[0].queue.insert(nested)
            conflictPrompts[0].isScanning = false
            finishPromptIfAnswered()
        }
    }

    /// Drops the copy or the move being asked about: nothing was touched.
    func cancelConflict() {
        if !conflictPrompts.isEmpty { conflictPrompts.removeFirst() }
    }

    private func finishPromptIfAnswered() {
        guard let prompt = conflictPrompts.first, prompt.queue.current == nil else { return }
        conflictPrompts.removeFirst()
        // Starting nothing keeps what could be redone.
        if prompt.urls.allSatisfy({ prompt.queue.resolutions[$0] == .skip }) { return }
        start(prompt)
    }

    private func start(_ prompt: ConflictPrompt) {
        let resolutions = prompt.queue.resolutions
        switch prompt.mode {
        case .copy:
            perform(
                .copy(sources: prompt.urls, to: prompt.folder, resolutions: resolutions),
                actionName: "la copie", activity: "Copie…", afterSuccess: prompt.afterSuccess
            )
        case .move:
            perform(
                .move(sources: prompt.urls, to: prompt.folder, resolutions: resolutions),
                actionName: "le déplacement", activity: "Déplacement…", afterSuccess: prompt.afterSuccess
            )
        }
    }

    private nonisolated static func volume(of folder: URL) -> String {
        (try? folder.resourceValues(forKeys: [.volumeURLKey]))?.volume?.path ?? folder.path
    }

    private func beginActivity(_ name: String) {
        runningOperations += 1
        activity = name
    }

    private func endActivity() {
        runningOperations -= 1
        if runningOperations == 0 { activity = nil }
    }

    /// Runs an operation in the background and makes it undoable.
    ///
    /// The undo entry is registered right away, while the operation is still
    /// running: that is the only moment the undo manager can tell whether it
    /// belongs to the undo or to the redo stack. What it will actually do is
    /// filled in when the operation ends.
    private func perform(
        _ operation: FileOperation,
        actionName: String,
        activity: String,
        renameCreated: Bool = false,
        afterSuccess: (@MainActor () -> Void)? = nil
    ) {
        let record = UndoRecord()
        undoRecords.append(record)
        if let undoManager {
            undoManager.registerUndo(withTarget: record) { [weak self] record in
                MainActor.assumeIsolated {
                    self?.revert(record, actionName: actionName)
                }
            }
            undoManager.setActionName(actionName)
        }

        beginActivity(activity)
        // Copies and moves can take long: they are listed, with their
        // progress, in every window.
        let transfer = TransferCenter.shared.begin(operation)

        Task {
            let outcome = await executor.run(operation, monitor: transfer?.monitor)
            if let transfer { TransferCenter.shared.end(transfer) }

            endActivity()
            record.inverse = outcome.undo
            if outcome.undo == nil {
                // Nothing to undo: drop the entry registered up front.
                undoManager?.removeAllActions(withTarget: record)
                undoRecords.removeAll { $0 === record }
            }
            if let failure = outcome.failure {
                present(failure, from: operation)
            } else if !outcome.isCancelled {
                afterSuccess?()
            }

            // Show the result: select what was created here, then refresh.
            if let folder = operationFolder {
                let here = outcome.affected
                    .map(Self.normalized)
                    .filter { $0.deletingLastPathComponent().path == folder.path }
                if !here.isEmpty {
                    pendingSelection = Set(here)
                    pendingRename = renameCreated ? here.first : nil
                }
                load(resetContent: false)
            }
        }
    }

    private func revert(_ record: UndoRecord, actionName: String) {
        guard let operation = record.inverse else {
            // The operation is still running, or left nothing to undo.
            NSSound.beep()
            return
        }
        perform(operation, actionName: actionName, activity: "Annulation…")
    }

    private func present(_ failure: FileOperationFailure, from operation: FileOperation) {
        let name = failure.url?.lastPathComponent ?? ""
        switch failure.reason {
        case .trashUnavailable:
            // No Trash on this volume (typical of network shares): offer to
            // delete for good instead.
            deleteConfirmation = DeleteConfirmation(urls: failure.remaining, becauseNoTrash: true)
        case .nameTaken:
            alert = OperationAlert(
                title: "Ce nom est déjà utilisé",
                message: "Un élément nommé « \(name) » existe déjà à cet endroit."
            )
        case .invalidName(let problem):
            alert = OperationAlert(title: "Nom impossible", message: Self.explanation(of: problem))
        case .differentFolders:
            alert = OperationAlert(
                title: "Compression impossible",
                message: "Les éléments à compresser doivent être dans le même dossier."
            )
        case .replaceNeedsTrash:
            // The folder written to, which is not always the one shown.
            switch operation {
            case .copy(_, let folder, _), .move(_, let folder, _):
                volumesWithoutTrash.insert(Self.volume(of: folder))
            default:
                break
            }
            alert = OperationAlert(
                title: "« \(name) » n'a pas été remplacé",
                message: "Ce lecteur n'a pas de corbeille : l'ancien élément est intact. Recommencez pour le remplacer définitivement."
            )
        case .intoItself:
            alert = OperationAlert(
                title: "Opération impossible",
                message: "Le dossier « \(name) » ne peut pas être copié ou déplacé dans lui-même."
            )
        case .notDeleted(let isProtected, let message):
            Task { await presentNotDeleted(failure.remaining, isProtected: isProtected, message: message) }
        case .system(let message):
            alert = OperationAlert(title: "L'opération a échoué", message: message)
        }
    }

    /// Says what is left after a deletion, and offers the Finder's help when
    /// it can give it: see `FinderTrash`.
    private func presentNotDeleted(_ urls: [URL], isProtected: Bool, message: String) async {
        let isOne = urls.count == 1
        let title = isOne
            ? "« \(urls[0].lastPathComponent) » n'a pas été supprimé"
            : "\(urls.count) éléments n'ont pas été supprimés"
        var parts: [String] = []
        if !isOne {
            let names = urls.prefix(3).map { "« \($0.lastPathComponent) »" }.joined(separator: ", ")
            let others = urls.count - 3
            parts.append("Il reste \(names)" + (others > 0 ? " et \(others) autre\(others > 1 ? "s" : "")." : "."))
        }
        guard isProtected else {
            alert = OperationAlert(title: title, message: (parts + [message]).joined(separator: " "))
            return
        }
        parts.append(isOne
            ? "macOS ne vous laisse pas le supprimer : il est verrouillé ou appartient à l'administrateur du Mac."
            : "macOS ne vous laisse pas les supprimer : ils sont verrouillés ou appartiennent à l'administrateur du Mac.")
        var finderDeletes: [URL] = []
        if urls.allSatisfy({ TrashFolder.contains($0, trash: trashURL) }) {
            if await FinderTrash.holdsOnly(urls, trash: trashURL) {
                finderDeletes = urls
                parts.append("Le Finder peut vider la corbeille à la place de BetterFinder, en demandant votre mot de passe si besoin.")
            } else {
                parts.append("Le Finder peut le faire, mais seulement en vidant toute la corbeille : choisissez « Vider la corbeille… ».")
            }
        }
        alert = OperationAlert(title: title, message: parts.joined(separator: " "), finderDeletes: finderDeletes)
    }

    /// Has the Finder empty the Trash: replaced by tests.
    @ObservationIgnored var finderTrashRunner: TrashPutBack.Runner = FinderTrash.osascript

    /// Has the Finder delete `urls`, which must be all the Trash holds.
    func emptyTrashWithFinder(of urls: [URL]) {
        beginActivity("Le Finder vide la corbeille…")
        Task {
            let failure = await FinderTrash.empty(of: urls, trash: trashURL, runner: finderTrashRunner)
            endActivity()
            switch failure {
            case nil:
                break
            case .notAllowed:
                alert = OperationAlert(
                    title: "BetterFinder ne peut pas demander au Finder",
                    message: "Autorisez-le dans Réglages Système > Confidentialité et sécurité > Automatisation, en cochant Finder sous BetterFinder."
                )
            case .holdsMore:
                alert = OperationAlert(
                    title: "La corbeille n'a pas été vidée",
                    message: "Elle contient maintenant d'autres éléments, ou ceux d'un autre disque, que le Finder supprimerait aussi. Pour tout supprimer, faites un clic droit sur la corbeille du Dock, puis « Vider la corbeille »."
                )
            case .failed(let message):
                alert = OperationAlert(title: "Le Finder n'a pas pu vider la corbeille", message: message)
            }
            load(resetContent: false)
        }
    }

    private static func explanation(of problem: FileNaming.Problem) -> String {
        switch problem {
        case .empty: "Le nom ne peut pas être vide."
        case .forbiddenCharacter: "Un nom ne peut contenir ni « / » ni « : »."
        case .reserved: "« . » et « .. » sont réservés par le système."
        }
    }

    // MARK: - Address bar

    /// Text put in the address field when editing starts.
    var addressText: String {
        switch location {
        case .computer:
            return Self.computerName
        case .folder(let url):
            return url.path
        case .drive(let id):
            return driveMonitor?.drive(id)?.url.absoluteString ?? ""
        }
    }

    func beginEditingAddress() {
        isEditingAddress = true
    }

    func endEditingAddress() {
        guard isEditingAddress else { return }
        isEditingAddress = false
        listFocusRequests += 1
    }

    /// Goes to what was typed in the address bar. Returns false when the
    /// text does not point to an existing file or folder, or to a share.
    func submitAddress(_ text: String) -> Bool {
        let typed = text.trimmingCharacters(in: .whitespaces)
        if typed.compare(Self.computerName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
            showComputer()
            return true
        }
        let base = currentURL ?? FileManager.default.homeDirectoryForCurrentUser
        switch PathParser.parse(text, relativeTo: base) {
        case .invalid:
            return false

        case .remote(let address):
            guard NetworkDrive.url(fromAddress: address.absoluteString) != nil else { return false }
            if let drive = driveMonitor?.drives.first(where: { $0.pointsTo(address) }) {
                openDrive(drive.id)
            } else {
                // An unknown share: offer to add it as a network drive.
                endEditingAddress()
                driveEditor = DriveEditorRequest(address: address.absoluteString)
            }
            return true

        case .local(let url):
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                return false
            }
            if isDirectory.boolValue {
                navigate(to: url)
            } else {
                navigate(to: url.deletingLastPathComponent(), selecting: Self.normalized(url))
            }
            return true
        }
    }

    // MARK: - Loading

    private func load(resetContent: Bool, keepsPage: Bool = true) {
        keepsPageWhileLoading = keepsPage
        loadGeneration += 1
        let generation = loadGeneration
        // Going elsewhere ends the search.
        if resetContent, !searchText.isEmpty {
            searchText = ""
        }

        // A drive's page, or a folder on a drive whose server is gone: there
        // is nothing to list, and trying would only wait on a dead mount.
        guard case .folder(let url) = location else {
            showNoContent(blockedBy: nil)
            return
        }
        if let monitor = driveMonitor,
           let drive = monitor.drive(containing: url),
           monitor.status(of: drive.id) == .offline {
            showNoContent(blockedBy: drive.id)
            return
        }

        let wasBlocked = blockedDrive != nil
        blockedDrive = nil
        accessDenied = false
        if resetContent || wasBlocked {
            allItems = []
            items = []
            selection = []
            state = .loading
            // Inside the same working tree the branch stays on screen while
            // the new folder loads; elsewhere it no longer applies.
            if let root = gitInfo?.root, !Self.isInside(url, root) {
                gitInfo = nil
            }
            watcher.watch(url) { [weak self] in
                Task { @MainActor in self?.contentChanged() }
            }
        }

        pendingLoads += 1
        Task {
            defer { pendingLoads -= 1 }
            do {
                let listing = try await DirectoryLoader.load(url)
                guard generation == loadGeneration else { return }
                allItems = listing.items.map(Self.normalized)
                isLocalVolume = listing.isLocalVolume
                state = .loaded
                sidebarTree.folderLoaded(url, items: allItems)
                applyFilterAndSort()
                refreshGit()
                // The folder changed (files were moved, deleted…): the
                // results may be out of date.
                if isSearching { startSearch() }
                if !pendingSelection.isEmpty {
                    let found = pendingSelection.intersection(items.map(\.url))
                    pendingSelection = []
                    if !found.isEmpty {
                        selection = found
                    }
                }
                if let url = pendingRename {
                    pendingRename = nil
                    if items.contains(where: { $0.url == url }) {
                        renameRequestCount += 1
                        renameRequest = RenameRequest(id: renameRequestCount, url: url)
                    }
                }
            } catch {
                guard generation == loadGeneration else { return }
                allItems = []
                items = []
                selection = []
                accessDenied = TrashFolder.isPermissionDenied(error)
                state = .failed(error.localizedDescription)
                refreshGit()
            }
        }
    }

    private func showNoContent(blockedBy drive: UUID?) {
        watcher.stop()
        accessDenied = false
        blockedDrive = drive
        pendingSelection = []
        pendingRename = nil
        allItems = []
        items = []
        selection = []
        state = .loaded
        refreshGit()
    }

    // MARK: - Git

    /// Asks Git again about the folder shown. Called after each listing of
    /// the folder, when `.git` changes and when the app comes to the front.
    ///
    /// Git is never run on a network drive: it would read the whole working
    /// tree over the network, or wait on a server that is gone.
    func refreshGit() {
        gitGeneration += 1
        let generation = gitGeneration
        guard AppSettings.showsGitInfo,
              state == .loaded,
              isLocalVolume,
              let folder = operationFolder,
              driveMonitor?.drive(containing: folder) == nil
        else {
            if gitInfo != nil { gitInfo = nil }
            watchGit(nil)
            return
        }
        watchGit(GitReader.root(containing: folder))
        pendingGitReads += 1
        Task {
            defer { pendingGitReads -= 1 }
            // Watch, then read: a branch switched in between would be missed.
            await gitWatcher.waitUntilWatching()
            let info = await GitReader.read(folder)
            guard generation == gitGeneration else { return }
            if info != gitInfo { gitInfo = info }
        }
    }

    /// Switches the repository of the folder shown to another branch.
    /// `remoteBranch` ("origin/name") creates the local branch following it.
    func switchBranch(to branch: String, remoteBranch: Bool = false) {
        guard let root = gitInfo?.root, branch != gitInfo?.status.branch else { return }
        runningOperations += 1
        activity = "Changement de branche…"
        Task {
            let failure = await GitReader.switchBranch(in: root, to: branch, remoteBranch: remoteBranch)
            runningOperations -= 1
            if runningOperations == 0 { activity = nil }
            if let failure {
                alert = OperationAlert(title: "Impossible de changer de branche", message: failure)
            }
            // The folder shown may not exist on the new branch: fall back
            // on the closest one that does.
            if var folder = operationFolder {
                var isDirectory: ObjCBool = false
                while folder.path != root.path, folder.path != "/",
                      !(FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory)
                          && isDirectory.boolValue) {
                    folder = folder.deletingLastPathComponent()
                }
                if folder.path != operationFolder?.path {
                    navigate(to: folder)
                    return
                }
            }
            sidebarTree.reload()
            load(resetContent: false)
        }
    }

    private func watchGit(_ root: URL?) {
        guard root != gitWatchedRoot else { return }
        gitWatchedRoot = root
        guard let root else {
            gitWatcher.stop()
            return
        }
        gitWatcher.watch(root.appending(path: ".git")) { [weak self] in
            Task { @MainActor in self?.refreshGit() }
        }
    }

    private static func isInside(_ url: URL, _ root: URL) -> Bool {
        url.path == root.path || url.path.hasPrefix(root.path == "/" ? "/" : root.path + "/")
    }

    private func applyFilterAndSort() {
        let source = isSearching ? searchItems : allItems
        // Hidden items are always listed in the Trash: they keep it full in
        // the Dock, so leaving them out would call empty a Trash that is not.
        let listsHidden = isOnTrash
        let visible = showHidden ? source : source.filter {
            !$0.isHidden || (listsHidden && TrashFolder.fills($0.url))
        }
        items = visible.sorted(by: sort)
        let urls = Set(items.map(\.url))
        if !selection.isSubset(of: urls) {
            selection.formIntersection(urls)
        }
    }

    // MARK: - URL normalization

    /// One spelling per location, so that URLs can be compared: no trailing
    /// slash, no "." or ".." segment.
    nonisolated static func normalized(_ url: URL) -> URL {
        URL(filePath: url.standardizedFileURL.path, directoryHint: .notDirectory)
    }

    nonisolated static func normalized(_ item: FileItem) -> FileItem {
        FileItem(
            url: normalized(item.url),
            name: item.name,
            isDirectory: item.isDirectory,
            isPackage: item.isPackage,
            isHidden: item.isHidden,
            size: item.size,
            modificationDate: item.modificationDate,
            kind: item.kind
        )
    }
}

/// What the network drive sheet is opened for.
/// How a folder is drawn.
enum ViewMode: String, CaseIterable {
    /// A sortable table: name, date, type, size.
    case details
    /// A grid of large icons.
    case icons

    static let defaultsKey = "ViewMode"

    static var saved: ViewMode {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(ViewMode.init) ?? .details
    }

    var title: String {
        switch self {
        case .details: "Détails"
        case .icons: "Icônes"
        }
    }

    var symbol: String {
        switch self {
        case .details: "list.bullet"
        case .icons: "square.grid.2x2"
        }
    }
}

struct DriveEditorRequest: Identifiable {
    let id = UUID()
    /// The drive being edited, or `nil` to add a new one.
    var existing: NetworkDrive?
    /// Address to start with when adding a drive.
    var address = ""

    init(existing: NetworkDrive? = nil, address: String = "") {
        self.existing = existing
        self.address = address
    }
}

/// Asks the file list to start editing an item's name.
struct RenameRequest: Equatable {
    let id: Int
    let url: URL
}

/// An error shown in an alert.
struct OperationAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    /// What the alert offers to have the Finder delete, if anything.
    var finderDeletes: [URL] = []
}

/// Items about to be deleted for good, pending the user's confirmation.
struct DeleteConfirmation: Identifiable {
    let id = UUID()
    let urls: [URL]
    /// True when the question comes up because the volume has no Trash.
    let becauseNoTrash: Bool
    /// True when these are all the items of the Trash, which is being emptied.
    var emptiesTrash = false
}

/// A copy or a move that has questions to ask before it starts.
struct ConflictPrompt: Identifiable {
    let id = UUID()
    let urls: [URL]
    let folder: URL
    let mode: TransferMode
    let hasTrash: Bool
    var queue: ConflictQueue
    let afterSuccess: (@MainActor () -> Void)?
    /// True while the content of merged folders is being looked at.
    var isScanning = false
}

/// One entry of the undo stack. `inverse` is filled when the operation it
/// undoes has finished.
@MainActor
private final class UndoRecord {
    var inverse: FileOperation?
}
