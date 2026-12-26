import BetterFinderCore
import SwiftUI

/// A row of the sidebar.
enum SidebarItem: Hashable {
    /// The computer's overview.
    case computer
    case place(URL)
    case drive(UUID)
    /// A folder of the tree, below one of the rows above.
    case folder(FolderTreeNode)
}

struct SidebarView: View {
    let model: BrowserModel
    @Environment(VolumeStore.self) private var volumeStore
    @Environment(DriveMonitor.self) private var driveMonitor

    @State private var driveToRemove: NetworkDrive?
    /// Explorer's "Expand to open folder".
    @AppStorage(SidebarSettings.followsLocationKey) private var followsLocation = false

    private var favoriteStore: FavoriteStore { .shared }
    private var favorites: [Favorite] { favoriteStore.urls.map(Favorite.init(url:)) }
    @State private var confirmsFavoritesReset = false
    @AppStorage(SidebarSettings.sectionOrderKey) private var savedSectionOrder = ""
    private var sectionOrder: SidebarSectionOrder { SidebarSectionOrder(savedSectionOrder) }

    var body: some View {
        List(selection: selection) {
            ForEach(sectionOrder.sections, id: \.self) { section in
                switch section {
                case .computer: computerSection
                case .favorites: favoritesSection
                case .drives: drivesSection
                case .places: placesSection
                }
            }
        }
        .listStyle(.sidebar)
        .animation(Motion.sidebar, value: arrangement)
        .onChange(of: model.currentURL, initial: true) { revealCurrentFolder() }
        .onChange(of: followsLocation) { revealCurrentFolder() }
        // A volume or a drive just showed up: the current folder may be on it.
        .onChange(of: treeRoots) { revealCurrentFolder() }
        .confirmationDialog(
            "Rétablir les favoris par défaut ?",
            isPresented: $confirmsFavoritesReset
        ) {
            Button("Rétablir", role: .destructive) { favoriteStore.reset() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Votre liste de favoris est remplacée par la liste d'origine. Les dossiers ne sont pas touchés.")
        }
        .confirmationDialog(
            "Retirer « \(driveToRemove?.name ?? "") » de la barre latérale ?",
            isPresented: Binding(
                get: { driveToRemove != nil },
                set: { if !$0 { driveToRemove = nil } }
            ),
            presenting: driveToRemove
        ) { drive in
            Button("Retirer", role: .destructive) { driveMonitor.remove(drive.id) }
            Button("Annuler", role: .cancel) {}
        } message: { _ in
            Text("Le lecteur n'est pas effacé : seul son raccourci disparaît. Vous pourrez l'ajouter à nouveau.")
        }
    }

    /// What makes rows appear, go away or change place: they then slide.
    ///
    /// The list must be told so. It ignores `withAnimation`, and its rows
    /// would jump.
    private struct Arrangement: Equatable {
        let order: String
        let favorites: [URL]
        let drives: [UUID]
        let volumeChanges: Int
        let treeChanges: Int
    }

    private var arrangement: Arrangement {
        Arrangement(
            order: savedSectionOrder,
            favorites: favoriteStore.urls,
            drives: driveMonitor.drives.map(\.id),
            volumeChanges: volumeStore.changes,
            treeChanges: model.sidebarTree.changes
        )
    }

    // MARK: - Sections

    private var computerSection: some View {
        Section {
            Label(BrowserModel.computerName, systemImage: "desktopcomputer")
                .sidebarRow { model.showComputer() }
                .tag(SidebarItem.computer)
                .movableSection(.computer, order: $savedSectionOrder)
        }
    }

    private var favoritesSection: some View {
        Section {
            ForEach(favorites) { favorite in
                FolderBranch(node: FolderTreeNode(root: favorite.url, url: favorite.url), model: model) {
                    FavoriteRow(favorite: favorite, model: model)
                        .contextMenu { favoriteMenu(for: favorite.url) }
                }
            }
        } header: {
            // Drop a folder on the title to add it.
            sectionHeader(.favorites, onFiles: addFavorites) {
                Text("Favoris")
                Spacer()
                Button("Ajouter un dossier aux favoris", systemImage: "plus") { chooseFavorites() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .help("Ajouter un dossier aux favoris")
            }
        }
    }

    private var drivesSection: some View {
        Section {
            ForEach(driveMonitor.drives) { drive in
                if let root = mountedRoot(of: drive) {
                    FolderBranch(node: FolderTreeNode(root: root, url: root), model: model) {
                        driveRow(drive)
                    }
                } else {
                    // Not connected: the row stays, with nothing to unfold.
                    driveRow(drive)
                }
            }
            if driveMonitor.drives.isEmpty {
                Button {
                    model.driveEditor = DriveEditorRequest()
                } label: {
                    Label("Ajouter un lecteur…", systemImage: "plus")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        } header: {
            sectionHeader(.drives) {
                Text("Lecteurs réseau")
                Spacer()
                Button("Ajouter un lecteur réseau", systemImage: "plus") {
                    model.driveEditor = DriveEditorRequest()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .help("Ajouter un lecteur réseau")
            }
        }
    }

    private var placesSection: some View {
        Section {
            ForEach(localVolumes) { volume in
                let url = BrowserModel.normalized(volume.url)
                FolderBranch(node: FolderTreeNode(root: url, url: url), model: model) {
                    HStack {
                        Label(volume.name, systemImage: volume.symbolName)
                        if volume.canEject {
                            Spacer(minLength: 4)
                            Button("Éjecter « \(volume.name) »", systemImage: "eject.fill") {
                                model.eject(volume)
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help("Éjecter")
                        }
                    }
                        .sidebarRow { model.navigate(to: url) }
                        .tag(SidebarItem.place(url))
                        .contextMenu {
                            placeMenu(for: url)
                            if volume.canEject {
                                Divider()
                                Button("Éjecter") { model.eject(volume) }
                            }
                        }
                        .folderDrop(on: url, model: model)
                        .opensInNewTabOnMiddleClick(url, model: model)
                }
            }
            // Files dropped on the Trash are put in it.
            Label(DisplayName.trash, systemImage: "trash")
                .sidebarRow { model.showTrash() }
                .tag(SidebarItem.place(model.trashURL))
                .contextMenu { trashMenu }
                .folderDrop(on: model.trashURL, model: model)
                .opensInNewTabOnMiddleClick(model.trashURL, model: model)
        } header: {
            sectionHeader(.places) {
                Text("Emplacements")
                Spacer()
            }
        }
    }

    /// The title of a section. Drag it onto another one to move the section,
    /// or use its menu. `onFiles` receives the files dropped on it.
    private func sectionHeader(
        _ section: SidebarSection,
        onFiles: (([URL]) -> Bool)? = nil,
        @ViewBuilder content: () -> some View
    ) -> some View {
        HStack(content: content)
            .contentShape(Rectangle())
            .movableSection(section, order: $savedSectionOrder, onFiles: onFiles)
    }

    // MARK: - Network drives

    private func driveRow(_ drive: NetworkDrive) -> some View {
        NetworkDriveRow(drive: drive, status: driveMonitor.status(of: drive.id))
            .sidebarRow { model.openDrive(drive.id) }
            .tag(SidebarItem.drive(drive.id))
            .contextMenu { driveMenu(for: drive) }
            .folderDrop(on: mountedRoot(of: drive), model: model)
            .opensInNewTabOnMiddleClick(mountedRoot(of: drive), model: model)
    }

    /// Root folder of a drive whose content can be read right now.
    private func mountedRoot(of drive: NetworkDrive) -> URL? {
        guard case .mounted(let folder) = driveMonitor.status(of: drive.id) else { return nil }
        return BrowserModel.normalized(folder)
    }

    @ViewBuilder
    private func driveMenu(for drive: NetworkDrive) -> some View {
        let status = driveMonitor.status(of: drive.id)
        let hasMount = driveMonitor.volumeRoots[drive.id] != nil

        if case .mounted(let folder) = status {
            Button("Ouvrir") { model.openDrive(drive.id) }
            Button("Ouvrir dans un nouvel onglet") { model.openInNewTab(folder) }
            Button("Ouvrir dans le terminal") { model.openInTerminal(folder) }
            favoriteToggle(for: BrowserModel.normalized(folder))
        } else {
            Button("Connecter") { model.openDrive(drive.id) }
                .disabled(status == .connecting)
        }
        if hasMount {
            Button("Déconnecter") {
                Task { await driveMonitor.disconnect(drive.id) }
            }
        }
        Divider()
        Button("Modifier…") { model.driveEditor = DriveEditorRequest(existing: drive) }
        Button("Retirer de la barre latérale…", role: .destructive) { driveToRemove = drive }
    }

    private var localVolumes: [VolumeInfo] {
        volumeStore.volumes(besides: driveMonitor)
    }

    @ViewBuilder
    private var trashMenu: some View {
        Button("Ouvrir") { model.showTrash() }
        Button("Ouvrir dans un nouvel onglet") { model.openInNewTab(model.trashURL) }
        Divider()
        Button("Vider la corbeille…") { model.askToEmptyTrash() }
    }

    @ViewBuilder
    private func placeMenu(for url: URL) -> some View {
        Button("Ouvrir") { model.navigate(to: url) }
        Button("Ouvrir dans un nouvel onglet") { model.openInNewTab(url) }
        Button("Ouvrir dans le terminal") { model.openInTerminal(url) }
        Divider()
        favoriteToggle(for: url)
    }

    // MARK: - Favorites

    /// Menu of a favorite: open, reorder, remove.
    @ViewBuilder
    private func favoriteMenu(for url: URL) -> some View {
        Button("Ouvrir") { model.navigate(to: url) }
        Button("Ouvrir dans un nouvel onglet") { model.openInNewTab(url) }
        Button("Ouvrir dans le terminal") { model.openInTerminal(url) }
        Divider()
        Button("Monter") { favoriteStore.moveUp(url) }
            .disabled(!favoriteStore.list.canMoveUp(url))
        Button("Descendre") { favoriteStore.moveDown(url) }
            .disabled(!favoriteStore.list.canMoveDown(url))
        Divider()
        Button("Retirer des favoris") { favoriteStore.remove(url) }
        Button("Rétablir les favoris par défaut…") { confirmsFavoritesReset = true }
    }

    @ViewBuilder
    private func favoriteToggle(for url: URL) -> some View {
        if favoriteStore.contains(url) {
            Button("Retirer des favoris") { favoriteStore.remove(url) }
        } else {
            Button("Ajouter aux favoris") { favoriteStore.add([url]) }
        }
    }

    /// "+" of the Favorites header: pick folders in a panel.
    private func chooseFavorites() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Ajouter"
        panel.message = "Choisissez les dossiers à ajouter aux favoris."
        guard panel.runModal() == .OK else { return }
        favoriteStore.add(panel.urls)
    }

    /// Folders dropped on the title of the favorites. Files are ignored.
    private func addFavorites(_ urls: [URL]) -> Bool {
        let folders = urls.filter(Self.isFolder)
        guard !folders.isEmpty else { return false }
        favoriteStore.add(folders)
        return true
    }

    private static func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return url.isFileURL && FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    // MARK: - Folder tree

    /// Folders of the rows that can be unfolded, in sidebar order.
    private var treeRoots: [URL] {
        favorites.map(\.url)
            + driveMonitor.drives.compactMap(mountedRoot)
            + localVolumes.map { BrowserModel.normalized($0.url) }
    }

    private func revealCurrentFolder() {
        guard followsLocation, model.displayedDriveID == nil, let current = model.currentURL else { return }
        model.sidebarTree.reveal(current, roots: treeRoots)
    }

    // MARK: - Selection

    /// Highlights the row of the current location, if it has one, and
    /// navigates when a row is clicked.
    private var selection: Binding<SidebarItem?> {
        Binding(
            get: { currentItem },
            set: { item in
                switch item {
                case .computer: model.showComputer()
                case .place(let url): model.navigate(to: url)
                case .drive(let id): model.openDrive(id)
                case .folder(let node): model.navigate(to: node.url)
                case nil: break
                }
            }
        )
    }

    private var currentItem: SidebarItem? {
        if model.isOnComputer {
            return .computer
        }
        if let id = model.displayedDriveID {
            return .drive(id)
        }
        guard let current = model.currentURL else { return nil }
        if let drive = driveMonitor.drives.first(where: { mountedRoot(of: $0) == current }) {
            return .drive(drive.id)
        }
        let places = favorites.map(\.url) + localVolumes.map { BrowserModel.normalized($0.url) } + [model.trashURL]
        if let place = places.first(where: { $0 == current }) {
            return .place(place)
        }
        // A folder shown in the tree, else the drive it is on.
        if let node = model.sidebarTree.visibleNode(for: current, roots: treeRoots, showHidden: model.showHidden) {
            return .folder(node)
        }
        return driveMonitor.drive(containing: current).map { .drive($0.id) }
    }

}

enum SidebarSettings {
    /// Whether the tree unfolds down to the folder shown in the window.
    static let followsLocationKey = "SidebarFollowsLocation"
    static let sectionOrderKey = "SidebarSectionOrder"

    private static let sectionPrefix = "betterfinder-section:"

    static func sectionPayload(_ section: SidebarSection) -> String { sectionPrefix + section.rawValue }

    static func section(in text: String) -> SidebarSection? {
        guard text.hasPrefix(sectionPrefix) else { return nil }
        return SidebarSection(rawValue: String(text.dropFirst(sectionPrefix.count)))
    }
}

extension View {
    /// Makes the whole row clickable, including when it is already selected:
    /// a list only reports selection *changes*, and Explorer goes back to a
    /// drive's root when its row is clicked again.
    func sidebarRow(action: @escaping () -> Void) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded(action))
    }
}

/// What a row of the sidebar can receive: files, or another row being moved,
/// whose payload is a text.
///
/// A row must have a single drop destination that takes both. With one for
/// each, macOS only asks the one on top, and the drags meant for the other
/// are refused.
enum SidebarDrop: Transferable {
    case file(URL)
    case row(String)

    static var transferRepresentation: some TransferRepresentation {
        // Files first: other apps may add their path as a text.
        ProxyRepresentation(importing: { (url: URL) in SidebarDrop.file(url) })
        ProxyRepresentation(importing: { (text: String) in SidebarDrop.row(text) })
    }
}

extension View {
    /// Takes the moved rows dropped here and, with `onFiles`, the files too.
    @ViewBuilder
    fileprivate func sidebarDrop(
        onFiles: (([URL]) -> Bool)?,
        onRow: @escaping ([String], CGPoint) -> Bool
    ) -> some View {
        if let onFiles {
            dropDestination(for: SidebarDrop.self) { drops, location in
                let files = drops.compactMap { drop in
                    if case .file(let url) = drop, url.isFileURL { url } else { nil }
                }
                guard files.isEmpty else { return onFiles(files) }
                let rows = drops.compactMap { drop in
                    if case .row(let text) = drop { text } else { nil }
                }
                return onRow(rows, location)
            }
        } else {
            dropDestination(for: String.self, action: onRow)
        }
    }

    /// Lets files be dropped on a row that stands for a folder. Nothing
    /// happens when the row has no folder to receive them (a drive that is
    /// not connected).
    func folderDrop(on folder: URL?, model: BrowserModel) -> some View {
        dropDestination(for: URL.self) { urls, _ in
            guard let folder else { return false }
            return model.drop(urls.filter(\.isFileURL), into: folder)
        }
    }
}

extension View {
    /// Lets a section title, or the computer's row, be dragged onto another
    /// one, and gives it the same moves in a menu. `order` is the saved order,
    /// `onFiles` receives the files dropped here.
    func movableSection(
        _ section: SidebarSection,
        order saved: Binding<String>,
        onFiles: (([URL]) -> Bool)? = nil
    ) -> some View {
        let order = SidebarSectionOrder(saved.wrappedValue)
        func change(_ edit: (inout SidebarSectionOrder) -> Void) {
            var updated = SidebarSectionOrder(saved.wrappedValue)
            edit(&updated)
            saved.wrappedValue = updated.saved
        }
        return draggable(SidebarSettings.sectionPayload(section))
            .sidebarDrop(onFiles: onFiles) { texts, _ in
                guard let moved = texts.compactMap(SidebarSettings.section(in:)).first else { return false }
                change { $0.move(moved, onto: section) }
                return true
            }
            .contextMenu {
                Button("Monter") { change { $0.move(section, by: -1) } }
                    .disabled(!order.canMove(section, by: -1))
                Button("Descendre") { change { $0.move(section, by: 1) } }
                    .disabled(!order.canMove(section, by: 1))
            }
    }
}

/// A favorite's row. Drag it to reorder: dropped on the upper half of
/// another favorite it goes before, on the lower half after.
struct FavoriteRow: View {
    let favorite: Favorite
    let model: BrowserModel
    @State private var height: CGFloat = 24

    var body: some View {
        Label {
            Text(verbatim: favorite.name)
        } icon: {
            FavoriteIcon(symbol: favorite.symbol, custom: FolderCustomIcon.of(favorite.url))
        }
            .sidebarRow { model.navigate(to: favorite.url) }
            .tag(SidebarItem.place(favorite.url))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .draggable(Self.payload(for: favorite.url))
            .sidebarDrop(onFiles: { model.drop($0, into: favorite.url) }) { texts, location in
                guard let path = texts.compactMap(Self.path(in:)).first else { return false }
                FavoriteStore.shared.move(
                    URL(filePath: path),
                    relativeTo: favorite.url,
                    after: location.y > height / 2
                )
                return true
            }
            .opensInNewTabOnMiddleClick(favorite.url, model: model)
    }

    private static let prefix = "betterfinder-favorite:"

    private static func payload(for url: URL) -> String { prefix + url.path }

    private static func path(in text: String) -> String? {
        text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : nil
    }
}

/// The icon of a favorite: the symbol or emoji put on the folder if it has
/// one, else an SF Symbol, except for Applications, whose "A" of the Finder
/// is no symbol but a picture that ships with macOS.
private struct FavoriteIcon: View {
    let symbol: String
    let custom: FolderCustomIcon?

    private static let applications: NSImage? = {
        let image = NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle"
            + "/Contents/Resources/SidebarApplicationsFolder.icns")
        image?.isTemplate = true
        return image
    }()

    var body: some View {
        if case .emoji(let emoji) = custom {
            Text(verbatim: emoji)
        } else if case .symbol(let name) = custom,
            NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil {
            Image(systemName: name)
        } else if symbol == Favorite.applicationsSymbol, let image = Self.applications {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: 16, height: 16)
        } else {
            Image(systemName: symbol == Favorite.applicationsSymbol ? "square.grid.2x2" : symbol)
        }
    }
}

/// A shortcut to a folder.
struct Favorite: Identifiable {
    let url: URL
    let name: String
    let symbol: String

    var id: URL { url }

    /// Stands for the Finder's Applications picture, see `FavoriteIcon`.
    static let applicationsSymbol = "applications"

    /// A favorite for a folder: the standard ones keep their own symbol.
    init(url: URL) {
        let normalized = BrowserModel.normalized(url)
        self.url = normalized
        name = DisplayName.of(normalized)
        symbol = (Self.defaults + Self.others).first { $0.url == normalized }?.symbol ?? "folder"
    }

    init(url: URL, name: String, symbol: String) {
        self.url = url
        self.name = name
        self.symbol = symbol
    }

    /// The main folders of the user: what "Ce Mac" shows, and the favorites
    /// of a fresh install.
    static var defaults: [Favorite] {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        return favorites([
            (home, "house"),
            (files.urls(for: .desktopDirectory, in: .userDomainMask).first, "menubar.dock.rectangle"),
            (files.urls(for: .documentDirectory, in: .userDomainMask).first, "doc"),
            (files.urls(for: .downloadsDirectory, in: .userDomainMask).first, "arrow.down.circle"),
            (files.urls(for: .applicationDirectory, in: .localDomainMask).first, applicationsSymbol),
        ])
    }

    /// Folders with their own symbol that are not favorites of a fresh install.
    private static var others: [Favorite] {
        favorites([(FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first, "photo")])
    }

    private static func favorites(_ entries: [(URL?, String)]) -> [Favorite] {
        entries.compactMap { url, symbol in
            guard let url else { return nil }
            let normalized = BrowserModel.normalized(url)
            return Favorite(url: normalized, name: DisplayName.of(normalized), symbol: symbol)
        }
    }
}
