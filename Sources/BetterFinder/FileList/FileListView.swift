import BetterFinderCore
import SwiftUI

/// The file table plus what is shown over it when there is nothing to list.
struct FileListView: View {
    let model: BrowserModel

    var body: some View {
        if model.isOnComputer {
            ComputerView(model: model)
        } else if let driveID = model.displayedDriveID {
            UnavailableDriveView(model: model, driveID: driveID)
        } else if let folder = model.currentURL {
            table(for: folder)
        }
    }

    private func table(for folder: URL) -> some View {
        let state = FileTableView.State(
            folder: folder,
            items: model.items,
            selection: model.selection,
            sort: model.sort,
            isLocalVolume: model.isLocalVolume,
            focusRequests: model.listFocusRequests,
            cutURLs: model.clipboard.cutURLs,
            renameRequest: model.renameRequest,
            gitStates: model.gitInfo?.states ?? [:],
            showsExtensions: model.showsExtensions,
            isLoading: model.state == .loading,
            keepsPageWhileLoading: model.keepsPageWhileLoading,
            isSearching: model.isSearching
        )
        // On top of each other: both are there while one fades into the other.
        return ZStack {
            switch model.viewMode {
            case .details:
                FileTableView(model: model, state: state).transition(.opacity)
            case .icons:
                FileIconsView(model: model, state: state).transition(.opacity)
            }
        }
        .animation(Motion.viewMode, value: model.viewMode)
        .overlay { placeholder }
    }

    @ViewBuilder
    private var placeholder: some View {
        switch model.state {
        case .loading:
            LateSpinner()
        case .failed where model.accessDenied:
            AccessDeniedView(isTrash: model.isInTrash)
        case .failed(let message):
            ContentUnavailableView {
                Label("Impossible d'ouvrir ce dossier", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Réessayer") { model.reload() }
            }
        case .loaded:
            if model.isSearching {
                if model.items.isEmpty {
                    if model.isSearchRunning {
                        ProgressView()
                            .controlSize(.small)
                            .allowsHitTesting(false)
                    } else {
                        ContentUnavailableView.search(text: model.searchText)
                            .allowsHitTesting(false)
                    }
                }
            } else if model.items.isEmpty {
                if model.isOnTrash {
                    ContentUnavailableView("La corbeille est vide", systemImage: "trash")
                        .allowsHitTesting(false)
                } else {
                    ContentUnavailableView("Ce dossier est vide", systemImage: "folder")
                        .allowsHitTesting(false)
                }
            }
        }
    }
}

/// The spinner of a folder that takes its time. Most are read before it
/// would show: it would only blink.
private struct LateSpinner: View {
    @State private var isShown = false

    var body: some View {
        ProgressView()
            .controlSize(.small)
            .allowsHitTesting(false)
            .opacity(isShown ? 1 : 0)
            .task {
                try? await Task.sleep(for: .seconds(Motion.spinnerDelay))
                if !Task.isCancelled { isShown = true }
            }
    }
}
