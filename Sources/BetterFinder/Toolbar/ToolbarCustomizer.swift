import BetterFinderCore
import SwiftUI
import UniformTypeIdentifiers

/// The sheet of a browser window where the user composes the toolbar. The
/// same editor is a tab of the Settings window.
struct ToolbarCustomizer: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Personnaliser la barre d'outils")
                .font(.headline)
            ToolbarEditor()
            HStack {
                Spacer()
                Button("Terminé") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 520, idealWidth: 720, maxWidth: .infinity,
               minHeight: 440, idealHeight: 540, maxHeight: .infinity)
    }
}

/// Composes the toolbar: the toolbar itself on top, what can be added below.
///
/// - Drag an element from below into the toolbar to add it, or double-click
///   it to add it at the end.
/// - Drag a button of the toolbar to move it.
/// - Drag it out, onto the area below, or click its cross, to remove it.
///
/// Changes apply at once, in every window.
struct ToolbarEditor: View {
    var store = ToolbarLayoutStore.shared
    @State private var frames: [String: CGRect] = [:]
    /// Where the element being dragged would go.
    @State private var insertion: Insertion?
    /// True while an element is held over the area below.
    @State private var isOverPalette = false
    @State private var hovered: String?
    /// True while the pointer is over the toolbar, which then shows its spaces.
    @State private var isOverBar = false
    /// The width the buttons of the toolbar can take.
    @State private var barWidth: CGFloat = 0

    private enum Insertion: Equatable {
        case before(String)
        case end
    }

    /// The gap between two rows, when the toolbar needs several.
    private static let spacing: CGFloat = 8
    private static let inset: CGFloat = 8
    private nonisolated static let barSpace = "toolbarEditorBar"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Barre d'outils").font(.subheadline.weight(.semibold))
            bar
            Text("Glissez un bouton pour le déplacer, ou hors de la barre pour le retirer.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("À ajouter")
                .font(.subheadline.weight(.semibold))
                .padding(.top, 10)
            palette
            HStack {
                Text("Glissez un élément dans la barre, à l'endroit voulu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Rétablir par défaut") { store.reset() }
            }
            .padding(.top, 4)
        }
    }

    // MARK: - Toolbar

    private var bar: some View {
        BarLayout(rowSpacing: Self.spacing) {
            ForEach(Array(zip(items, [nil] + items.map(Optional.some))), id: \.0) { item, previous in
                barItem(item)
                    .layoutValue(key: BarGap.self, value: gap(before: item, after: previous) * scale)
                    .layoutValue(key: BarStretches.self, value: item == "address")
            }
        }
        // In its own stack: the one `background` makes centers its views.
        .background(alignment: .topLeading) {
            ZStack(alignment: .topLeading) { capsules }
        }
        .coordinateSpace(.named(Self.barSpace))
        .frame(maxWidth: .infinity, minHeight: BarTile.height, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .padding(Self.inset)
        .background(RoundedRectangle(cornerRadius: 14).fill(.quaternary.opacity(0.3)))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.accentColor, lineWidth: insertion == nil ? 0 : 2)
        }
        .onHover { isOverBar = $0 }
        .contentShape(Rectangle())
        .onDrop(of: [.plainText], delegate: ToolbarDropDelegate(
            moved: { insertion = $0.map(insertion(at:)) },
            dropped: { payload, point in drop(payload, at: point) }
        ))
    }

    private var items: [String] { store.layout.items }

    /// Buttons that share a capsule touch, and a space is its own gap.
    private func gap(before item: String, after previous: String?) -> CGFloat {
        guard let previous, !ToolbarLayout.isSpace(item), !ToolbarLayout.isSpace(previous),
              !ToolbarLayout.sharesCapsule(previous, item) else { return 0 }
        return 8
    }

    /// How much the toolbar is reduced to stay on one row, like the real one.
    /// Below the smallest scale, buttons would be too small to grab: the
    /// toolbar then takes several rows.
    private var scale: CGFloat {
        let needed = zip(items, [nil] + items.map(Optional.some)).reduce(CGFloat(0)) { width, pair in
            width + gap(before: pair.0, after: pair.1) + BarTile.width(of: pair.0, capsuleEdges: capsuleEdges(of: pair.0))
        }
        guard barWidth > 0, needed > barWidth else { return 1 }
        // A hair less, so that rounding does not send the last button down.
        return max(0.6, (barWidth - 1) / needed)
    }

    /// The ends of its capsule that a button is at: both when it is alone.
    private func capsuleEdges(of item: String) -> Edge.Set {
        guard let index = items.firstIndex(of: item) else { return .horizontal }
        var edges: Edge.Set = []
        if index == 0 || !ToolbarLayout.sharesCapsule(items[index - 1], item) { edges.insert(.leading) }
        if index == items.count - 1 || !ToolbarLayout.sharesCapsule(item, items[index + 1]) { edges.insert(.trailing) }
        return edges
    }

    /// The glass capsules behind the buttons, joined the way macOS does.
    private var capsules: some View {
        ForEach(Array(capsuleFrames.enumerated()), id: \.offset) { _, frame in
            Color.clear
                .frame(width: frame.width, height: frame.height)
                .glassEffect(.regular, in: .capsule)
                .offset(x: frame.minX, y: frame.minY)
        }
    }

    private var capsuleFrames: [CGRect] {
        var result: [CGRect] = []
        var last: String?
        for item in items where !ToolbarLayout.isSpace(item) {
            guard let frame = frames[item] else { continue }
            if let last, let current = result.last, current.minY == frame.minY,
               let index = items.firstIndex(of: item), items[index - 1] == last,
               ToolbarLayout.sharesCapsule(last, item) {
                result[result.count - 1] = current.union(frame)
            } else {
                result.append(frame)
            }
            last = item
        }
        return result
    }

    private func barItem(_ item: String) -> some View {
        BarTile(item: item, showsSpace: isOverBar || insertion != nil, capsuleEdges: capsuleEdges(of: item), scale: scale)
            .overlay(alignment: .topTrailing) {
                if hovered == item {
                    Button { remove(item) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white, .gray)
                    }
                    .buttonStyle(.plain)
                    .offset(x: 6, y: -6)
                    .help("Retirer « \(ToolbarItemInfo.title(of: item)) »")
                }
            }
            .onHover { inside in
                if inside { hovered = item } else if hovered == item { hovered = nil }
            }
            .overlay(alignment: .leading) {
                if insertion == .before(item) { marker.offset(x: -1.5) }
            }
            .overlay(alignment: .trailing) {
                if insertion == .end, item == store.layout.items.last {
                    marker.offset(x: 1.5)
                }
            }
            .zIndex(hovered == item ? 1 : 0)
            .help(ToolbarItemInfo.title(of: item))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.barSpace)) } action: { frames[item] = $0 }
            .onDrag { Payload.provider(Payload.existing(item)) } preview: { BarTile(item: item, showsSpace: true) }
            .contextMenu {
                Button("Reculer", systemImage: "chevron.left") { store.moveUp(item) }
                    .disabled(!store.layout.canMoveUp(item))
                Button("Avancer", systemImage: "chevron.right") { store.moveDown(item) }
                    .disabled(!store.layout.canMoveDown(item))
                Divider()
                Button("Retirer de la barre d'outils", systemImage: "minus.circle") { remove(item) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ToolbarItemInfo.title(of: item))
            .accessibilityAction(named: "Retirer") { remove(item) }
    }

    /// The line that shows where the element goes.
    private var marker: some View {
        Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, -3)
    }

    // MARK: - Palette

    private var palette: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8, alignment: .top)], spacing: 10) {
                ForEach(store.layout.available, id: \.self) { item in
                    paletteItem(ToolbarItemInfo.title(of: item), symbol: ToolbarItemInfo.symbol(of: item),
                                payload: Payload.existing(item)) { store.add(item) }
                }
                paletteItem("Espace", symbol: "rectangle.split.2x1", payload: Payload.newFixed) {
                    store.addSpace(.fixed)
                }
                paletteItem("Espace flexible", symbol: "arrow.left.and.right", payload: Payload.newFlexible) {
                    store.addSpace(.flexible)
                }
            }
            .padding(12)
        }
        .frame(minHeight: 160, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.25)))
        .overlay {
            if isOverPalette {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .allowsHitTesting(false)
            }
        }
        // Dropping a button of the toolbar here takes it out.
        .onDrop(of: [.plainText], delegate: ToolbarDropDelegate(
            moved: { isOverPalette = $0 != nil },
            dropped: { payload, _ in
                if let item = Payload.item(in: payload) { remove(item) }
            }
        ))
    }

    private func paletteItem(_ title: String, symbol: String, payload: String,
                             add: @escaping () -> Void) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .imageScale(.large)
                .frame(width: 44, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(.background))
            Text(title)
                .font(.caption)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onDrag { Payload.provider(payload) }
        .onTapGesture(count: 2, perform: add)
        .help("Glissez dans la barre d'outils, ou double-cliquez pour ajouter à la fin")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, add)
    }

    // MARK: - Editing

    private func insertion(at point: CGPoint) -> Insertion {
        target(at: point).map(Insertion.before) ?? .end
    }

    private func target(at point: CGPoint) -> String? {
        ToolbarDrop.target(at: CGPoint(x: point.x - Self.inset, y: point.y - Self.inset),
                           items: store.layout.items, frames: frames, spacing: Self.spacing)
    }

    private func drop(_ payload: String, at point: CGPoint) {
        let target = target(at: point)
        switch payload {
        case Payload.newFixed: store.addSpace(.fixed, before: target)
        case Payload.newFlexible: store.addSpace(.flexible, before: target)
        default:
            if let item = Payload.item(in: payload) { store.place(item, before: target) }
        }
    }

    private func remove(_ item: String) {
        store.remove(item)
        frames[item] = nil
        if hovered == item { hovered = nil }
    }
}

/// An item of the toolbar being composed, drawn like the real one. The
/// capsule behind it belongs to the editor, since neighbours share it.
private struct BarTile: View {
    static let height: CGFloat = 34
    private static let buttonWidth: CGFloat = 30

    let item: String
    /// Spaces are empty, like in the toolbar, until there is a reason to
    /// show where to grab them.
    let showsSpace: Bool
    var capsuleEdges: Edge.Set = .horizontal
    var scale: CGFloat = 1

    /// The width of an item at full size; the least one for the address bar.
    static func width(of item: String, capsuleEdges: Edge.Set) -> CGFloat {
        switch item {
        case "address": return 76
        case "search": return 118
        case "viewMode": return 2 * buttonWidth + 6
        default: break
        }
        switch ToolbarLayout.spaceKind(of: item) {
        case .fixed: return 12
        case .flexible: return 44
        case nil:
            // A button alone is as wide as high: its capsule is a circle.
            let margin = (height - buttonWidth) / 2
            return buttonWidth + (capsuleEdges.contains(.leading) ? margin : 0)
                + (capsuleEdges.contains(.trailing) ? margin : 0)
        }
    }

    var body: some View {
        content
            .font(.system(size: 13 * scale))
            .frame(height: Self.height * scale)
            .contentShape(Rectangle())
    }

    private var width: CGFloat { Self.width(of: item, capsuleEdges: capsuleEdges) * scale }

    @ViewBuilder
    private var content: some View {
        switch item {
        case "address":
            Text(BrowserModel.computerName)
                .fontWeight(.medium)
                .lineLimit(1)
                .padding(.horizontal, 10 * scale)
                .frame(minWidth: width, maxWidth: .infinity, alignment: .leading)
        case "search":
            HStack(spacing: 6 * scale) {
                Image(systemName: "magnifyingglass")
                Text("Rechercher").lineLimit(1)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10 * scale)
            .frame(width: width, alignment: .leading)
        case "viewMode":
            HStack(spacing: 0) {
                ForEach(ViewMode.allCases, id: \.self) { mode in
                    Image(systemName: mode.symbol)
                        .frame(width: Self.buttonWidth * scale, height: 28 * scale)
                        .background {
                            if mode == .saved { Circle().fill(.quaternary) }
                        }
                }
            }
            .frame(width: width)
        default:
            if ToolbarLayout.isSpace(item) {
                RoundedRectangle(cornerRadius: 5 * scale)
                    .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .opacity(showsSpace ? 0.7 : 0)
                    .padding(.vertical, 5 * scale)
                    .padding(.horizontal, 1)
                    .frame(width: width)
            } else {
                // The margin at an end of the capsule goes on that side only.
                Image(systemName: ToolbarItemInfo.symbol(of: item))
                    .frame(width: Self.buttonWidth * scale)
                    .padding(capsuleEdges, (Self.height - Self.buttonWidth) / 2 * scale)
            }
        }
    }
}

/// What travels while an element is dragged: text with a prefix of our own,
/// so that any other text dropped here is ignored.
private enum Payload {
    static let prefix = "betterfinder-toolbar:"
    static let newFixed = prefix + "new:fixed"
    static let newFlexible = prefix + "new:flexible"

    static func existing(_ item: String) -> String { prefix + item }

    /// The identifier of the button carried by `payload`, if it is one.
    static func item(in payload: String) -> String? {
        guard payload.hasPrefix(prefix), !payload.hasPrefix(prefix + "new:") else { return nil }
        return String(payload.dropFirst(prefix.count))
    }

    static func provider(_ payload: String) -> NSItemProvider {
        NSItemProvider(object: payload as NSString)
    }
}

/// Follows an element dragged over an area: `moved` gets its place, then
/// `nil` when it leaves or is dropped.
private struct ToolbarDropDelegate: DropDelegate {
    let moved: @MainActor (CGPoint?) -> Void
    let dropped: @MainActor @Sendable (String, CGPoint) -> Void

    func dropEntered(info: DropInfo) { moved(info.location) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        moved(info.location)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { moved(nil) }

    func performDrop(info: DropInfo) -> Bool {
        moved(nil)
        guard let provider = info.itemProviders(for: [.plainText]).first else { return false }
        let point = info.location
        let dropped = dropped
        _ = provider.loadObject(ofClass: String.self) { payload, _ in
            guard let payload else { return }
            Task { @MainActor in dropped(payload, point) }
        }
        return true
    }
}

/// The gap to leave before a view, unless it starts a row.
private struct BarGap: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

/// Whether a view takes the room left in its row.
private struct BarStretches: LayoutValueKey {
    static let defaultValue = false
}

/// Lays the toolbar out on one row, or several when it does not fit.
private struct BarLayout: Layout {
    var rowSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(width: bounds.width, subviews: subviews).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var rowStart = 0
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        /// Gives the room left in the row to the view that stretches.
        func endRow() {
            let left = width - x
            if left.isFinite, left > 0,
               let index = (rowStart..<frames.count).first(where: { subviews[$0][BarStretches.self] }) {
                frames[index].size.width += left
                for next in frames.indices.suffix(from: index + 1) { frames[next].origin.x += left }
                x += left
            }
            usedWidth = max(usedWidth, x)
        }

        for subview in subviews {
            // The narrowest size: only the address bar has a wider one.
            let size = subview.sizeThatFits(ProposedViewSize(width: 0, height: nil))
            var gap = frames.count == rowStart ? 0 : subview[BarGap.self]
            if frames.count > rowStart, x + gap + size.width > width {
                endRow()
                rowStart = frames.count
                x = 0
                y += rowHeight + rowSpacing
                rowHeight = 0
                gap = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x + gap, y: y), size: size))
            x += gap + size.width
            rowHeight = max(rowHeight, size.height)
        }
        endRow()
        return (frames, CGSize(width: usedWidth, height: y + rowHeight))
    }
}
