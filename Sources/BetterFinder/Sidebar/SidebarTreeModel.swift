import BetterFinderCore
import Foundation
import Observation

/// The folder tree of one window's sidebar: which rows are unfolded, and the
/// sub-folders read so far. Folders are read when their row is unfolded.
@MainActor
@Observable
final class SidebarTreeModel {
    /// The tree of the app's windows: a row unfolded in a tab is unfolded in
    /// the others too.
    static let shared = SidebarTreeModel()

    private(set) var tree = FolderTree()
    /// Counts the times rows appeared or went away.
    private(set) var changes = 0
    /// Folders being read.
    private(set) var loading: Set<URL> = []

    /// Tells whether a folder is on a network drive whose server is gone:
    /// reading it would only wait on a dead mount.
    @ObservationIgnored var isUnreachable: @MainActor (URL) -> Bool = { _ in false }

    // MARK: - Reading the tree

    func isExpanded(_ node: FolderTreeNode) -> Bool {
        tree.isExpanded(node)
    }

    func subfolders(of folder: URL, showHidden: Bool) -> [FileItem]? {
        tree.subfolders(of: folder, showHidden: showHidden)
    }

    func isLeaf(_ folder: URL, showHidden: Bool) -> Bool {
        tree.isLeaf(folder, showHidden: showHidden)
    }

    func visibleNode(for url: URL, roots: [URL], showHidden: Bool) -> FolderTreeNode? {
        tree.visibleNode(for: url, roots: roots, showHidden: showHidden)
    }

    // MARK: - Unfolding

    func setExpanded(_ node: FolderTreeNode, _ isExpanded: Bool) {
        if tree.isExpanded(node) != isExpanded { changes += 1 }
        tree.setExpanded(node, isExpanded)
        if isExpanded {
            // Known content is shown right away, and checked again.
            load(node.url)
        }
    }

    /// Unfolds a row the user asked for. Its folder is read first when that is
    /// quick: the list only slides rows it knows as it unfolds. Otherwise the
    /// row unfolds on "Chargement…".
    func unfold(_ node: FolderTreeNode) {
        if tree.subfolders(of: node.url, showHidden: true) == nil, !isUnreachable(node.url),
           let listing = DirectoryLoader.load(node.url, within: Motion.unfoldingWait) {
            tree.setContent(listing.items.map(BrowserModel.normalized), of: node.url)
        }
        setExpanded(node, true)
    }

    /// Unfolds the tree down to a folder ("Expand to open folder" in Explorer).
    func reveal(_ url: URL, roots: [URL]) {
        let unfolded = tree.expanded.count
        defer { if tree.expanded.count != unfolded { changes += 1 } }
        for folder in tree.reveal(url, roots: roots)
        where tree.subfolders(of: folder, showHidden: true) == nil {
            load(folder)
        }
    }

    // MARK: - Content

    /// The window just listed a folder: the tree gets its sub-folders for free.
    func folderLoaded(_ url: URL, items: [FileItem]) {
        setContent(items, of: url)
    }

    /// The rows below an unfolded folder slide to make room, or close up.
    private func setContent(_ items: [FileItem], of folder: URL) {
        let old = tree.subfolders(of: folder, showHidden: true)
        tree.setContent(items, of: folder)
        if tree.expandedFolders.contains(folder), old != tree.subfolders(of: folder, showHidden: true) {
            changes += 1
        }
    }

    /// Reads again every unfolded folder, and forgets the others.
    func reload() {
        tree.forgetCollapsedFolders()
        for folder in tree.expandedFolders {
            load(folder)
        }
    }

    private func load(_ folder: URL) {
        guard !loading.contains(folder), !isUnreachable(folder) else { return }
        loading.insert(folder)
        Task {
            // A folder that cannot be read (no permission, gone) has nothing
            // to unfold.
            let items = (try? await DirectoryLoader.load(folder))?.items ?? []
            loading.remove(folder)
            setContent(items.map(BrowserModel.normalized), of: folder)
        }
    }
}
