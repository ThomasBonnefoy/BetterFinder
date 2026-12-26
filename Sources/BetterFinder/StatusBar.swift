import BetterFinderCore
import SwiftUI

/// Explorer-style status bar: item count and selection summary.
struct StatusBar: View {
    let model: BrowserModel

    var body: some View {
        HStack(spacing: 16) {
            // A drive's page and the computer's overview list no file:
            // counting items would be noise.
            // Nothing is counted while the folder is read either: it would
            // say "0 élément" for an instant.
            if model.displayedDriveID == nil, !model.isOnComputer, !model.accessDenied, model.state != .loading {
                Text(model.isSearching
                    ? Self.resultsText(model.items.count)
                    : Self.countText(model.items.count))
                let selected = model.selectedItems
                if !selected.isEmpty {
                    Text(Self.selectionText(selected))
                }
                if model.isSearching, selected.count == 1, let item = selected.first {
                    Text("Dans " + Self.folderText(of: item.url))
                }
            }
            Spacer()
            if let info = model.gitInfo {
                GitStatusLabel(info: info) { branch, remote in
                    model.switchBranch(to: branch, remoteBranch: remote)
                }
            }
            if model.isSearchRunning {
                ProgressView().controlSize(.mini)
                Text("Recherche…")
            }
            if !TransferCenter.shared.transfers.isEmpty {
                TransferStatusButton()
            } else if let activity = model.activity {
                ProgressView().controlSize(.mini)
                Text(activity)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(.bar)
    }

    static func countText(_ count: Int) -> String {
        count > 1 ? "\(count) éléments" : "\(count) élément"
    }

    static func resultsText(_ count: Int) -> String {
        count > 1 ? "\(count) résultats" : "\(count) résultat"
    }

    /// Folder holding an item, with the home folder written as "~".
    static func folderText(of url: URL) -> String {
        (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }

    /// The total size of a selection, when all of it is files; otherwise a
    /// reminder that folder sizes are in the Properties.
    static func selectionDetail(_ selected: [FileItem]) -> String {
        guard selected.allSatisfy({ $0.size != nil }) else {
            return "Les tailles de dossiers s'affichent dans les propriétés."
        }
        return "Taille totale : " + FileFormat.size(selected.reduce(Int64(0)) { $0 + ($1.size ?? 0) })
    }

    static func selectionText(_ selected: [FileItem]) -> String {
        var text = selected.count > 1
            ? "\(selected.count) éléments sélectionnés"
            : "1 élément sélectionné"
        // Folder sizes are unknown: only give a total for plain files.
        if selected.allSatisfy({ $0.size != nil }) {
            let total = selected.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
            text += " · " + FileFormat.size(total)
        }
        return text
    }
}
