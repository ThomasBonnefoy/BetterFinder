import AppKit
import BetterFinderCore
import QuickLookUI
import SwiftUI

/// The pane on the right of the list ("Panneau d'informations" of Explorer): a
/// preview and the details of the selected item, or of the
/// folder shown when nothing is selected.
struct PreviewPane: View {
    let model: BrowserModel

    /// The width the user gave the pane, remembered between launches.
    @AppStorage(PreviewPane.widthKey) private var width = PreviewPane.standardWidth

    /// False while the pane slides in. Quick Look takes a moment to start,
    /// which would show in the movement.
    @State private var isInPlace = Motion.isReduced

    static let widthKey = "PreviewPaneWidth"
    static let standardWidth = 300.0
    static let widthRange = 220.0...640.0

    static func clamped(_ width: Double) -> Double {
        min(max(width, widthRange.lowerBound), widthRange.upperBound)
    }

    var body: some View {
        let selected = model.selectedItems
        VStack(spacing: 0) {
            if model.isOnComputer {
                computerContent
            } else if selected.count == 1, let item = selected.first {
                ItemDetails(model: model, item: item, isCurrentFolder: false)
                    .id(item.url)
            } else if selected.count > 1 {
                placeholder(
                    icon: "square.on.square",
                    title: "\(selected.count) éléments sélectionnés",
                    detail: StatusBar.selectionDetail(selected)
                )
            } else if let folder = model.currentURL {
                // Nothing selected: the folder being shown.
                ItemDetails(
                    model: model,
                    item: FileItem(url: folder, name: model.title, isDirectory: true, kind: "Dossier"),
                    isCurrentFolder: true
                )
                .id(folder)
            }
        }
        .frame(width: Self.clamped(width))
        .frame(maxHeight: .infinity)
        .background(.background)
        // Drawn over the edge of the pane, next to the divider.
        .overlay(alignment: .leading) { ResizeHandle(width: $width) }
        .environment(\.showsQuickLook, isInPlace)
        .task {
            try? await Task.sleep(for: .seconds(Motion.panelDuration))
            isInPlace = true
        }
    }

    /// On the computer's overview: the folder or disk whose tile is selected.
    @ViewBuilder
    private var computerContent: some View {
        if let url = model.computerSelection {
            ItemDetails(
                model: model,
                item: FileItem(url: url, name: DisplayName.of(url), isDirectory: true, kind: "Dossier"),
                // A whole disk is not walked, and there is no list to take
                // the properties from.
                isCurrentFolder: BrowserLocation.isVolumeRoot(url),
                offersProperties: false
            )
            .id(url)
        } else {
            placeholder(
                icon: "info.circle",
                title: "Aucune sélection",
                detail: "Cliquez sur un dossier ou un disque pour voir ses informations."
            )
        }
    }

    private func placeholder(icon: String, title: String, detail: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: icon)
        } description: {
            Text(detail)
        }
    }

    /// The details shown under the preview: what the list already knows, then
    /// what was read from the disk since (`info`, and `measure` for folders).
    static func details(
        of item: FileItem, info: ItemInfo? = nil, measure: FolderMeasure? = nil
    ) -> [(label: String, value: String)] {
        var rows: [(String, String)] = [("Type", info?.kind ?? item.kind)]
        if let size = item.size ?? info?.fileSize {
            rows.append(("Taille", FileFormat.size(size)))
        } else if let measure {
            rows.append(("Taille", FileFormat.size(measure.bytes) + (measure.unreadable > 0 ? " (au moins)" : "")))
            rows.append((
                "Contenu",
                "\(PropertiesView.plural(measure.files, "fichier")), \(PropertiesView.plural(measure.folders, "dossier"))"
            ))
        }
        if let created = info?.created { rows.append(("Créé", FileFormat.date(created))) }
        if let date = item.modificationDate ?? info?.modified { rows.append(("Modifié", FileFormat.date(date))) }
        if let opened = info?.lastOpened { rows.append(("Ouvert", FileFormat.date(opened))) }
        rows.append(("Emplacement", (item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath))
        var attributes: [String] = []
        if info?.isReadOnly == true { attributes.append("Lecture seule") }
        if info?.isHidden == true { attributes.append("Masqué") }
        rows.append(("Attributs", attributes.joined(separator: ", ")))
        return rows.filter { !$0.1.isEmpty }
    }
}

/// The left edge of the pane: drag it to make the pane wider or narrower,
/// double-click it to go back to the standard width.
private struct ResizeHandle: View {
    @Binding var width: Double
    /// Width when the drag started.
    @State private var initialWidth: Double?

    var body: some View {
        Color.clear
            .frame(width: 8)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(
                // In global coordinates: the handle moves with the drag.
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = initialWidth ?? PreviewPane.clamped(width)
                        initialWidth = start
                        width = PreviewPane.clamped(start - drag.translation.width)
                    }
                    .onEnded { _ in initialWidth = nil }
            )
            .onTapGesture(count: 2) { width = PreviewPane.standardWidth }
            .accessibilityLabel("Largeur du panneau d'informations")
            .accessibilityAdjustableAction { direction in
                width = PreviewPane.clamped(width + (direction == .increment ? 20 : -20))
            }
    }
}

/// The preview and the details of one item. Its dates and, for a folder, its
/// size are read while it is shown.
private struct ItemDetails: View {
    let model: BrowserModel
    let item: FileItem
    /// The folder of the window, shown when nothing is selected. It is not
    /// measured: opening the home folder must not walk the whole of it.
    let isCurrentFolder: Bool
    var offersProperties = true

    @Environment(\.showsQuickLook) private var showsQuickLook
    @State private var info: ItemInfo?
    @State private var measure: FolderMeasure?
    @State private var isMeasuring = false

    var body: some View {
        VStack(spacing: 0) {
            preview(of: item)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(8)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.name)
                        .font(.headline)
                        .lineLimit(3)
                        .textSelection(.enabled)
                    ForEach(PreviewPane.details(of: item, info: info, measure: measure), id: \.label) { detail in
                        HStack(alignment: .firstTextBaseline) {
                            Text(detail.label).foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            Text(detail.value).multilineTextAlignment(.trailing).textSelection(.enabled)
                        }
                        .font(.callout)
                    }
                    if isMeasuring {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Calcul de la taille…").foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                    if !isCurrentFolder, offersProperties {
                        Button("Propriétés…") { model.showProperties() }
                            .controlSize(.small)
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .frame(height: 250)
        }
        // Read again when the file changes under the same name.
        .task(id: item) { await load() }
    }

    /// A Quick Look preview, except for folders (nothing to show) and for
    /// network shares, where reading the file just to preview it could be
    /// slow: both show the icon.
    @ViewBuilder
    private func preview(of item: FileItem) -> some View {
        if item.isBrowsable || !model.isLocalVolume || !showsQuickLook {
            Image(nsImage: FileIcon.image(for: item, isLocalVolume: model.isLocalVolume))
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 128, maxHeight: 128)
        } else {
            QuickLookPreview(url: item.url)
        }
    }

    private func load() async {
        let url = item.url
        let (read, isLocal) = await Task.detached(priority: .userInitiated) {
            let isLocal = (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal ?? true
            return (ItemInfo.read(url), isLocal)
        }.value
        guard !Task.isCancelled else { return }
        info = read
        measure = nil
        // Walking a folder of a share would read all of it over the network.
        guard !isCurrentFolder, isLocal, read?.needsMeasuring == true else { return }
        // Arrowing down a list must not start a walk on every row.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        isMeasuring = true
        defer { isMeasuring = false }
        measure = await FolderSize.measure([url])
    }
}

extension EnvironmentValues {
    /// Whether the information pane may show the content of files yet.
    @Entry fileprivate var showsQuickLook = true
}

/// A Quick Look view for one file.
private struct QuickLookPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .compact) ?? QLPreviewView()
        view.autostarts = true
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        if (view.previewItem as? NSURL) as URL? != url {
            view.previewItem = url as NSURL
        }
    }

    static func dismantleNSView(_ view: QLPreviewView, coordinator: ()) {
        // Releases the preview process.
        view.close()
    }
}
