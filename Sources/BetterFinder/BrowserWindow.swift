import BetterFinderCore
import SwiftUI

/// One browser window, emptied when it closes.
///
/// A window and its content hold each other: left as they are, every window
/// or tab ever closed stays in memory, and slows down the ones still open.
struct BrowserWindow: View {
    @State private var isEmptied = false

    var body: some View {
        if isEmptied {
            Color.clear
        } else {
            BrowserContent(empty: { isEmptied = true })
        }
    }
}

/// What a browser window shows: sidebar on the left, file list on the right.
private struct BrowserContent: View {
    /// Takes this content out of its window, for good.
    let empty: () -> Void

    @State private var model = BrowserModel(start: LaunchOptions.startFolder, sidebarTree: .shared)
    /// The AppKit window, which new tabs are attached to.
    @State private var window: NSWindow?
    @Environment(\.openWindow) private var openWindow
    @Environment(VolumeStore.self) private var volumeStore
    @Environment(DriveMonitor.self) private var driveMonitor
    @Environment(\.undoManager) private var undoManager
    @AppStorage(AppSettings.showsGitInfoKey) private var showsGitInfo = true

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 170, ideal: 210, max: 320)
        } detail: {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    FileListView(model: model)
                    Divider()
                    StatusBar(model: model)
                }
                // A drive's page has nothing to describe.
                if model.showsPreviewPane, model.displayedDriveID == nil {
                    HStack(spacing: 0) {
                        Divider()
                        PreviewPane(model: model)
                    }
                    .transition(.move(edge: .trailing))
                }
            }
            // Whatever opened or closed the pane: button, menu or key.
            .animation(Motion.panel, value: model.showsPreviewPane)
            .background(SwipeNavigation(
                canGo: { $0 == .back ? model.canGoBack : model.canGoForward },
                go: { direction in
                    switch direction {
                    case .back:
                        guard model.canGoBack else { return false }
                        model.goBack(bySwipe: true)
                    case .forward:
                        guard model.canGoForward else { return false }
                        model.goForward(bySwipe: true)
                    }
                    return true
                }
            ))
            .navigationTitle(model.title)
            .toolbar(removing: .title)
            .toolbar {
                BrowserToolbar(model: model)
            }
        }
        .focusedSceneValue(\.browserModel, model)
        .background(WindowReader { window in
            // Before the window shows: a tab must not appear on its own first.
            // First: the tab bar decides about its "+" when it is created.
            WindowTabs.removeNewTabButton(from: window)
            WindowTabs.adopt(window)
            TabSpringLoading.register(model, for: window)
            DispatchQueue.main.async { self.window = window }
        })
        .task {
            TabSpringLoading.start()
            driveMonitor.start()
            model.attach(driveMonitor)
            model.tabOpener = { location, item in
                WindowTabs.request(location, selecting: item, in: window)
                openWindow(id: WindowTabs.sceneID)
            }
            model.windowOpener = { location, item in
                WindowTabs.request(location, selecting: item, in: nil)
                openWindow(id: WindowTabs.sceneID)
            }
            let tabLocation = WindowTabs.takeLocation()
            let tabItem = WindowTabs.takeItem()
            switch tabLocation {
            case .folder(let folder):
                model.start(at: folder, selecting: tabItem)
            case .computer:
                model.start(onComputer: true)
            case .drive, nil:
                // Not a tab: a window. It shows the first place another app
                // asked for while it was opening, and otherwise starts where
                // the app was asked to, or on the computer's overview.
                var asked = ExternalOpen.takePending()[...]
                if let first = asked.popFirst() {
                    model.start(at: first.folder, selecting: first.item)
                } else {
                    model.start(onComputer: LaunchOptions.startsOnComputer)
                }
                // This window is taken: the others go beside it.
                let target = ExternalOpenTarget.current
                model.show(Array(asked), in: target == .currentTab ? .newTab : target)
            }
            registerExternalOpen()
            if let address = LaunchOptions.takeShareAddress() {
                _ = model.submitAddress(address)
            }
        }
        // A disk or a share was mounted or ejected: check the drives again.
        .onChange(of: volumeStore.volumes) { driveMonitor.scheduleRefresh() }
        // Ejected from here, from the Finder or pulled out.
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { note in
            if let volume = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL {
                model.volumeWasUnmounted(volume)
            }
        }
        // A drive went online or offline: the window may have to switch
        // between its content and its "unavailable" page.
        .onChange(of: driveMonitor.statuses) { model.driveStatusesChanged() }
        // Back from a terminal or an editor: files and commits may have
        // changed without the folder shown being touched.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshGit()
        }
        .onChange(of: showsGitInfo) { model.refreshGit() }
        // The window in front is the one that takes the places other apps ask for.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if let window, note.object as? NSWindow === window { registerExternalOpen() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            if let window, note.object as? NSWindow === window { close(window) }
        }
        // A new window registers before it is known here: again, with it.
        .onChange(of: window) { registerExternalOpen() }
        // File operations are undone from the Edit menu of this window.
        .onChange(of: undoManager, initial: true) { model.undoManager = undoManager }
        .alert(
            model.alert?.title ?? "",
            isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } }),
            presenting: model.alert
        ) { alert in
            if alert.finderDeletes.isEmpty {
                Button("OK", role: .cancel) {}
            } else {
                Button("Vider avec le Finder", role: .destructive) {
                    model.emptyTrashWithFinder(of: alert.finderDeletes)
                }
                Button("Annuler", role: .cancel) {}
            }
        } message: { alert in
            Text(alert.message)
        }
        .alert(
            deleteTitle,
            isPresented: Binding(
                get: { model.deleteConfirmation != nil },
                set: { if !$0 { model.deleteConfirmation = nil } }
            ),
            presenting: model.deleteConfirmation
        ) { confirmation in
            Button(confirmation.emptiesTrash ? "Vider la corbeille" : "Supprimer", role: .destructive) {
                model.deletePermanently(confirmation.urls)
            }
            Button("Annuler", role: .cancel) {}
        } message: { confirmation in
            Text(confirmation.emptiesTrash
                ? "Les éléments de la corbeille seront supprimés définitivement. Cette action ne peut pas être annulée."
                : confirmation.becauseNoTrash
                ? "Ce lecteur n'a pas de corbeille. La suppression est immédiate et ne peut pas être annulée."
                : "Cette action ne peut pas être annulée.")
        }
        // Closing is decided by the model: a setter that cancelled would also
        // drop the question waiting behind this one.
        .sheet(item: Binding(get: { model.conflictPrompts.first }, set: { _ in })) { _ in
            ConflictSheet(model: model)
        }
        // Files dropped on a tab in the background: show who is asking.
        .onChange(of: model.conflictPrompts.first?.id) { _, id in
            if id != nil, let window { window.tabGroup?.selectedWindow = window }
        }
        .sheet(item: $model.batchRenameRequest) { request in
            BatchRenameSheet(request: request, apply: { model.renameMany($0) }, cancel: { model.batchRenameRequest = nil })
        }
        .sheet(item: $model.propertiesRequest) { request in
            PropertiesView(request: request) { model.propertiesRequest = nil }
        }
        .sheet(isPresented: $model.isCustomizingToolbar) {
            ToolbarCustomizer()
        }
        .sheet(item: $model.driveEditor) { request in
            NavigationStack {
                DriveEditorSheet(request: request) { drive in
                    if request.existing == nil {
                        withAnimation(Motion.sidebar) { driveMonitor.add(drive) }
                        model.openDrive(drive.id)
                    } else {
                        driveMonitor.update(drive)
                    }
                }
            }
        }
    }
}

extension BrowserContent {
    /// The window is about to close: lets go of what it shows. A window whose
    /// operation is still running, or has something to say, keeps it.
    private func close(_ window: NSWindow) {
        guard !model.needsItsWindow else { return }
        // They hold the model, which holds them.
        model.tabOpener = nil
        model.windowOpener = nil
        empty()
        // Now: SwiftUI does not update a window that is closed.
        window.contentView?.needsLayout = true
        window.layoutIfNeeded()
    }

    /// Makes this window the one that shows what other apps ask for, in itself,
    /// in tabs or in new windows (see `ExternalOpenTarget`).
    fileprivate func registerExternalOpen() {
        ExternalOpen.register { [weak model, weak window, openWindow] requests in
            let isClosed = window.map { !$0.isVisible && !$0.isMiniaturized && !NSApp.isHidden } ?? false
            guard let model, !isClosed else {
                // This window was closed: bringing it back would show it
                // empty. With no window left, the request waits for the one
                // the app opens; next to the Settings, it gets its own.
                guard NSApp.isHidden || NSApp.windows.contains(where: \.isVisible) else { return false }
                for request in requests {
                    WindowTabs.request(
                        .folder(BrowserModel.normalized(request.folder)),
                        selecting: request.item.map(BrowserModel.normalized), in: nil)
                    openWindow(id: WindowTabs.sceneID)
                }
                return true
            }
            let target = ExternalOpenTarget.current
            // Before the tabs open: bringing this window forward afterwards
            // would put its own tab back in front of the new ones.
            if target != .newWindow { window?.makeKeyAndOrderFront(nil) }
            model.show(requests, in: target)
            return true
        }
    }

    /// "Supprimer définitivement « a.txt » ?" or "… ces 3 éléments ?"
    fileprivate var deleteTitle: String {
        guard let urls = model.deleteConfirmation?.urls else { return "" }
        if model.deleteConfirmation?.emptiesTrash == true {
            return urls.count == 1
                ? "Vider la corbeille et supprimer définitivement 1 élément ?"
                : "Vider la corbeille et supprimer définitivement ces \(urls.count) éléments ?"
        }
        if urls.count == 1, let url = urls.first {
            return "Supprimer définitivement « \(url.lastPathComponent) » ?"
        }
        return "Supprimer définitivement ces \(urls.count) éléments ?"
    }
}

extension FocusedValues {
    /// Model of the frontmost browser window, for the menu bar commands.
    @Entry var browserModel: BrowserModel?
}

/// What the app was asked to do on the command line.
///
/// The start location is a named option, `-StartLocation <folder or share>`:
/// AppKit would take a bare path for a document to open and would then not
/// open the default window.
@MainActor
enum LaunchOptions {
    private static var startLocation: String? {
        UserDefaults.standard.string(forKey: "StartLocation")
    }

    /// Folder to show first when the command line names one. Home stands in
    /// when it names something else, such as a share that is not mounted.
    static var startFolder: URL {
        if let location = startLocation {
            var isDirectory: ObjCBool = false
            let path = (location as NSString).expandingTildeInPath
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                return URL(filePath: path)
            }
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// True when windows open on the computer's overview, like Explorer on
    /// "This PC": unless the settings say otherwise or the command line names
    /// a folder or a share (`-StartLocation ~/Documents`).
    static var startsOnComputer: Bool {
        guard let location = startLocation else { return AppSettings.opensOnComputer }
        return location.compare(BrowserModel.computerName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    private static var shareAddressTaken = false

    /// Share address asked on the command line (`-StartLocation smb://nas/share`).
    /// Only the first window gets it.
    static func takeShareAddress() -> String? {
        guard !shareAddressTaken else { return nil }
        shareAddressTaken = true
        guard let location = startLocation,
              location.contains("://") || location.hasPrefix("\\\\"),
              NetworkDrive.url(fromAddress: location) != nil
        else { return nil }
        return location
    }

    /// Drive list to use instead of the user's one, for development:
    /// `BETTERFINDER_DRIVES_FILE=/tmp/drives.json`.
    static var driveStore: NetworkDriveStore {
        if let path = ProcessInfo.processInfo.environment["BETTERFINDER_DRIVES_FILE"], !path.isEmpty {
            return NetworkDriveStore(fileURL: URL(filePath: path))
        }
        return NetworkDriveStore()
    }
}
