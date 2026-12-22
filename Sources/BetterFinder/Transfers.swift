import AppKit
import BetterFinderCore
import Observation
import SwiftUI

/// A copy or a move that is running.
struct Transfer: Identifiable {
    let id = UUID()
    let title: String
    let monitor = TransferMonitor()
}

/// The copies and moves running in the whole app: a transfer started in a
/// tab stays in sight from the others.
@MainActor
@Observable
final class TransferCenter {
    static let shared = TransferCenter()

    private(set) var transfers: [Transfer] = []

    /// A transfer over sooner than this opens no window: it would only flash.
    static let windowDelay = Duration.milliseconds(500)

    @ObservationIgnored private lazy var window = TransferWindow()

    /// Lists the operation if it transfers items; other operations are not
    /// followed.
    func begin(_ operation: FileOperation) -> Transfer? {
        guard let title = Self.title(of: operation) else { return nil }
        let transfer = Transfer(title: title)
        transfers.append(transfer)
        Task {
            try? await Task.sleep(for: Self.windowDelay)
            if transfers.contains(where: { $0.id == transfer.id }) {
                window.show()
            }
        }
        return transfer
    }

    func end(_ transfer: Transfer) {
        transfers.removeAll { $0.id == transfer.id }
        if transfers.isEmpty {
            window.close()
        }
    }

    static func title(of operation: FileOperation) -> String? {
        let verb: String
        let sources: [URL]
        let folder: URL
        switch operation {
        case .copy(let items, let destination, _):
            (verb, sources, folder) = ("Copie", items, destination)
        case .move(let items, let destination, _):
            (verb, sources, folder) = ("Déplacement", items, destination)
        default:
            return nil
        }
        let what = sources.count == 1
            ? "de « \(sources[0].lastPathComponent) »"
            : "de \(sources.count) éléments"
        return "\(verb) \(what) vers « \(DisplayName.of(folder)) »"
    }

    /// "1,2 Go sur 4 Go", or what is being done while the size is unknown.
    static func detail(of snapshot: TransferMonitor.Snapshot) -> String {
        if snapshot.isCancelled { return "Annulation…" }
        guard let total = snapshot.totalBytes else { return "Calcul de la taille…" }
        // Nothing to count: a move within a volume.
        guard total > 0 else { return snapshot.currentName ?? "En cours…" }
        return "\(FileFormat.size(snapshot.doneBytes)) sur \(FileFormat.size(total))"
    }
}

/// In the status bar: the progress of the transfers, and a click for the
/// detail of each, with the way to stop it.
struct TransferStatusButton: View {
    @State private var showsDetail = false

    var body: some View {
        let transfers = TransferCenter.shared.transfers
        Button {
            showsDetail.toggle()
        } label: {
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                HStack(spacing: 6) {
                    if let first = transfers.first {
                        Text(transfers.count == 1 ? first.title : "\(transfers.count) transferts")
                            .truncationMode(.middle)
                    }
                    progress(of: transfers)
                        .frame(width: 90)
                }
            }
        }
        .buttonStyle(.plain)
        .help("Afficher les transferts en cours")
        .popover(isPresented: $showsDetail, arrowEdge: .top) {
            TransferList()
                .frame(width: 340)
        }
    }

    /// The share done of all the transfers together.
    @ViewBuilder
    private func progress(of transfers: [Transfer]) -> some View {
        let snapshots = transfers.map(\.monitor.snapshot)
        let total = snapshots.reduce(Int64(0)) { $0 + ($1.totalBytes ?? 0) }
        if total > 0, snapshots.allSatisfy({ $0.totalBytes != nil }) {
            let done = snapshots.reduce(Int64(0)) { $0 + $1.doneBytes }
            ProgressView(value: Double(min(done, total)), total: Double(total))
                .controlSize(.small)
        } else {
            ProgressView().controlSize(.mini)
        }
    }
}

private struct TransferRow: View {
    let transfer: Transfer

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            let snapshot = transfer.monitor.snapshot
            VStack(alignment: .leading, spacing: 4) {
                Text(transfer.title)
                    .lineLimit(2)
                HStack {
                    if let fraction = snapshot.fraction, (snapshot.totalBytes ?? 0) > 0 {
                        ProgressView(value: fraction)
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                    Button("Annuler", systemImage: "xmark.circle.fill") { transfer.monitor.cancel() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .disabled(snapshot.isCancelled)
                        .help("Arrêter : ce qui est déjà transféré reste")
                }
                Text(TransferCenter.detail(of: snapshot))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

/// The window that comes up during a transfer, like Explorer's. It floats
/// over BetterFinder without taking the keyboard; closing it stops nothing,
/// and the status bar still shows the progress.
@MainActor
private final class TransferWindow {
    private var panel: NSPanel?

    func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        guard !panel.isVisible else { return }
        panel.center()
        panel.orderFrontRegardless()
    }

    func close() {
        panel?.close()
    }

    private func makePanel() -> NSPanel {
        let content = NSHostingController(rootView: TransferList().frame(width: 420))
        // The window follows the number of transfers.
        content.sizingOptions = .preferredContentSize
        let panel = NSPanel(contentViewController: content)
        panel.styleMask = [.titled, .closable, .nonactivatingPanel]
        panel.title = "Transferts en cours"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.tabbingMode = .disallowed
        return panel
    }
}

/// Every transfer with its progress and its stop button.
private struct TransferList: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(TransferCenter.shared.transfers) { TransferRow(transfer: $0) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
