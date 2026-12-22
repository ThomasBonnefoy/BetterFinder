import BetterFinderCore
import SwiftUI

/// Asks what to do with a name already taken, one item at a time.
struct ConflictSheet: View {
    let model: BrowserModel
    @State private var applyToAll = false

    var body: some View {
        if let prompt = model.conflictPrompts.first, let conflict = prompt.queue.current {
            question(conflict, of: prompt)
                // Each question starts with the box unticked.
                .onChange(of: conflict.id) { applyToAll = false }
        } else {
            // The content of merged folders is being looked at.
            VStack(spacing: 12) {
                ProgressView("Vérification des dossiers…")
                Button("Annuler", role: .cancel) { model.cancelConflict() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(24)
            .frame(width: 460)
            .interactiveDismissDisabled()
        }
    }

    private func question(_ conflict: TransferConflict, of prompt: ConflictPrompt) -> some View {
        let name = conflict.existing.url.lastPathComponent
        let folder = DisplayName.of(conflict.existing.url.deletingLastPathComponent())
        let others = prompt.queue.pending.filter { $0.kind == conflict.kind }.count - 1
        return VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: "« \(name) » existe déjà dans « \(folder) »")
                .font(.headline)
                .lineLimit(3)
            VStack(alignment: .leading, spacing: 8) {
                side("Déjà là", conflict.existing)
                side(prompt.mode == .move ? "À déplacer" : "À copier", conflict.source)
            }
            if let warning = warning(for: conflict) {
                Text(warning)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // A merge can bring more conflicts, so folders always offer it.
            if others > 0 {
                Toggle(allLabel(conflict.kind), isOn: $applyToAll)
            }
            HStack {
                Button("Annuler", role: .cancel) { model.cancelConflict() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                ForEach(conflict.allowed.reversed(), id: \.self) { resolution in
                    button(resolution)
                }
            }
        }
        .padding(20)
        .frame(width: 520)
        .interactiveDismissDisabled()
    }

    private func side(_ title: String, _ side: TransferConflict.Side) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: side.url.path))
                .resizable()
                .frame(width: 32, height: 32)
            VStack(alignment: .leading) {
                Text(title)
                Text(verbatim: details(of: side))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: side.url.deletingLastPathComponent().path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private func details(of side: TransferConflict.Side) -> String {
        let what = side.size.map(FileFormat.size) ?? "Dossier"
        guard let modified = side.modified else { return what }
        return "\(what), modifié le \(modified.formatted(date: .abbreviated, time: .shortened))"
    }

    private func warning(for conflict: TransferConflict) -> String? {
        if conflict.allowed.contains(.replaceForever) {
            return "Ce lecteur n'a pas de corbeille : l'ancien élément sera supprimé et ne pourra pas être récupéré, même avec Annuler."
        }
        if conflict.allowed.contains(.replace), conflict.existing.isDirectory {
            return "Remplacer met à la corbeille le dossier déjà là, avec tout son contenu."
        }
        return nil
    }

    private func allLabel(_ kind: TransferConflict.Kind) -> String {
        switch kind {
        case .files: "Appliquer à tous les fichiers en conflit"
        case .folders: "Appliquer à tous les dossiers en conflit"
        case .mixed: "Appliquer à tous les conflits entre un fichier et un dossier"
        }
    }

    @ViewBuilder
    private func button(_ resolution: ConflictResolution) -> some View {
        let answer = { model.answerConflict(resolution, applyToAll: applyToAll) }
        switch resolution {
        case .replace: Button("Remplacer", action: answer)
        case .replaceForever: Button("Remplacer définitivement", role: .destructive, action: answer)
        case .merge: Button("Fusionner", action: answer)
        case .keepBoth: Button("Conserver les deux", action: answer).keyboardShortcut(.defaultAction)
        case .skip: Button("Ignorer", action: answer)
        }
    }
}
