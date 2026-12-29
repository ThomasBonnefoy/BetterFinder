import BetterFinderCore
import SwiftUI

/// Keys of the preferences stored in the user defaults.
enum AppSettings {
    /// Whether new windows and new tabs open on the computer's overview
    /// (the default) or on the home folder.
    static let opensOnComputerKey = "OpensOnComputer"
    /// Whether hidden files are shown in new windows.
    static let showsHiddenFilesKey = "ShowsHiddenFiles"

    /// Whether the preview pane is open in new windows.
    static let showsPreviewPaneKey = "ShowsPreviewPane"

    static var showsPreviewPane: Bool {
        UserDefaults.standard.bool(forKey: showsPreviewPaneKey)
    }

    /// Whether the extensions of file names are shown ("a.txt") or hidden ("a").
    static let showsExtensionsKey = "ShowsExtensions"

    static var showsExtensions: Bool {
        UserDefaults.standard.object(forKey: showsExtensionsKey) as? Bool ?? true
    }

    /// Whether the branch and the changed files of Git repositories are shown.
    static let showsGitInfoKey = "ShowsGitInfo"

    static var showsGitInfo: Bool {
        UserDefaults.standard.object(forKey: showsGitInfoKey) as? Bool ?? true
    }

    static var opensOnComputer: Bool {
        UserDefaults.standard.object(forKey: opensOnComputerKey) as? Bool ?? true
    }

    static var showsHiddenFiles: Bool {
        UserDefaults.standard.bool(forKey: showsHiddenFilesKey)
    }
}

/// Where a place asked for by another app ("Show in Finder", a folder dropped
/// on the Dock icon...) is shown when BetterFinder already has a window.
enum ExternalOpenTarget: String, CaseIterable {
    case currentTab
    case newTab
    case newWindow

    static let defaultsKey = "ExternalOpenTarget"

    static var current: ExternalOpenTarget {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(Self.init) ?? .newTab
    }

    var title: String {
        switch self {
        case .currentTab: "Dans l'onglet affiché"
        case .newTab: "Dans un nouvel onglet"
        case .newWindow: "Dans une nouvelle fenêtre"
        }
    }
}

/// The version of the app, as written in its Info.plist by `bundle.sh`.
enum AppVersion {
    static var text: String {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let version = info["CFBundleShortVersionString"] as? String else { return "Développement" }
        guard let build = info["CFBundleVersion"] as? String else { return version }
        return "\(version) (build \(build))"
    }
}

/// The Settings window (Cmd+,).
struct SettingsView: View {
    @AppStorage(AppSettings.opensOnComputerKey) private var opensOnComputer = true
    @AppStorage(AppSettings.showsHiddenFilesKey) private var showsHiddenFiles = false
    @AppStorage(AppSettings.showsExtensionsKey) private var showsExtensions = true
    @AppStorage(AppSettings.showsPreviewPaneKey) private var showsPreviewPane = false
    @AppStorage(ViewMode.defaultsKey) private var viewMode = ViewMode.details.rawValue
    @AppStorage(SidebarSettings.followsLocationKey) private var sidebarFollowsLocation = false
    @AppStorage(AppSettings.showsGitInfoKey) private var showsGitInfo = true
    @AppStorage(TerminalLauncher.preferenceKey) private var terminal = ""
    @AppStorage(ExternalOpenTarget.defaultsKey) private var externalOpenTarget = ExternalOpenTarget.newTab
    @State private var finderState = DefaultFileViewer.state
    @State private var finderError: String?
    @State private var loginState = LoginItem.state
    @State private var loginError: String?
    @State private var choosesServices = false
    private let dockClicks = DockClicks.shared

    var body: some View {
        TabView {
            Tab("Général", systemImage: "gearshape") { general }
            Tab("Fichiers", systemImage: "folder") { files }
            Tab("Barre d'outils", systemImage: "menubar.rectangle") {
                ToolbarEditor()
                    .padding(20)
            }
            Tab("Intégration", systemImage: "puzzlepiece.extension") { integration }
        }
        .frame(minWidth: 520, idealWidth: 720, maxWidth: .infinity,
               minHeight: 420, idealHeight: 540, maxHeight: .infinity)
        .background(ResizableWindow())
    }

    private var general: some View {
        Form {
            Section("Ouverture") {
                Toggle("Ouvrir au démarrage du Mac", isOn: loginToggle)
                    .disabled(loginState == .notInstalled)
                Text(loginCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let loginError {
                    Text(loginError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if loginState == .needsApproval {
                    Text("macOS bloque cette ouverture : autorisez BetterFinder dans Réglages Système > Général > Ouverture.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button("Ouvrir les Réglages Système…") { LoginItem.openSystemSettings() }
                }
                Picker("Nouvelles fenêtres et onglets", selection: $opensOnComputer) {
                    Text(BrowserModel.computerName).tag(true)
                    Text("Dossier personnel").tag(false)
                }
            }
            Section("Barre latérale") {
                Toggle("Développer jusqu'au dossier ouvert", isOn: $sidebarFollowsLocation)
            }
            Section("À propos") {
                LabeledContent("Version") {
                    Text(verbatim: AppVersion.text).textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        // It may have been changed in the System Settings meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginState = LoginItem.state
        }
    }

    private var files: some View {
        Form {
            Section("Dans les nouvelles fenêtres") {
                Picker("Présentation", selection: $viewMode) {
                    ForEach(ViewMode.allCases, id: \.rawValue) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                Toggle("Afficher les fichiers masqués", isOn: $showsHiddenFiles)
                Toggle("Afficher les extensions de nom de fichier", isOn: $showsExtensions)
                Toggle("Ouvrir le panneau d'informations", isOn: $showsPreviewPane)
            }
            Section("Clic droit") {
                Button("Choisir les services affichés directement…") { choosesServices = true }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $choosesServices) { PinnedServicesSheet() }
    }

    private var integration: some View {
        Form {
            Section("Finder") {
                Toggle("Utiliser BetterFinder à la place du Finder", isOn: finderToggle)
                Text(finderCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let finderError {
                    Text(finderError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Picker("Afficher ce que demande une autre app", selection: $externalOpenTarget) {
                    ForEach(ExternalOpenTarget.allCases, id: \.self) { target in
                        Text(target.title).tag(target)
                    }
                }
            }
            Section("Dock") {
                Toggle("Ouvrir BetterFinder en cliquant sur le Finder", isOn: dockToggle(.finder))
                Toggle("N'avoir que cette icône dans le Dock", isOn: singleIconToggle)
                    .disabled(!dockClicks.wanted.contains(.finder))
                Toggle("Ouvrir la corbeille dans BetterFinder", isOn: dockToggle(.trash))
                Text(dockCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if dockClicks.status == .needsPermission {
                    Text("Pour reconnaître ces clics, BetterFinder doit être autorisé dans Réglages Système > Confidentialité et sécurité > Accessibilité.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button("Ouvrir les Réglages Système…") { dockClicks.openSystemSettings() }
                }
            }
            Section("Terminal") {
                Picker("Ouvrir les dossiers dans", selection: $terminal) {
                    Text(automaticTerminalTitle).tag("")
                    ForEach(installedTerminals) { app in
                        Text(app.name).tag(app.bundleID)
                    }
                }
            }
            Section("Git") {
                Toggle("Afficher la branche et l'état des fichiers dans les dépôts Git", isOn: $showsGitInfo)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            finderState = DefaultFileViewer.state
            dockClicks.update()
        }
    }
}

extension SettingsView {
    /// On as soon as one of the two system settings names BetterFinder, so
    /// that a half-done change can be undone.
    private var finderToggle: Binding<Bool> {
        Binding(
            get: { finderState != .off },
            set: { wanted in
                finderError = nil
                Task {
                    do {
                        if wanted {
                            try await DefaultFileViewer.enable()
                        } else {
                            try await DefaultFileViewer.disable()
                        }
                    } catch {
                        finderError = error.localizedDescription
                    }
                    finderState = DefaultFileViewer.state
                }
            }
        )
    }

    private var loginToggle: Binding<Bool> {
        Binding(
            get: { loginState == .on || loginState == .needsApproval },
            set: { wanted in
                loginError = nil
                do {
                    try LoginItem.setEnabled(wanted)
                } catch {
                    loginError = error.localizedDescription
                }
                loginState = LoginItem.state
                // Refused by the user's own choice: said below, with the way out.
                if loginState == .needsApproval { loginError = nil }
            }
        )
    }

    private var loginCaption: String {
        guard loginState != .notInstalled else {
            return "Pour cela, BetterFinder doit être dans le dossier Applications."
        }
        return "BetterFinder se lance avec la session, sans ouvrir de fenêtre."
    }

    private func dockToggle(_ item: DockItem) -> Binding<Bool> {
        Binding(get: { dockClicks.wanted.contains(item) }, set: { dockClicks.setWanted($0, for: item) })
    }

    private var singleIconToggle: Binding<Bool> {
        Binding(
            get: { dockClicks.wantsSingleIcon && dockClicks.wanted.contains(.finder) },
            set: { dockClicks.setWantsSingleIcon($0) }
        )
    }

    private var dockCaption: String {
        let base = "Ces clics dans le Dock ouvrent BetterFinder tant qu'il est lancé. Pour qu'il le soit toujours : Réglages > Général > Ouvrir au démarrage du Mac."
        guard dockClicks.wantsSingleIcon, dockClicks.wanted.contains(.finder) else {
            return base + " Le clic droit et les fichiers glissés dessus ne changent pas : les fenêtres du Finder restent accessibles par un clic droit sur son icône."
        }
        return base + " Un clic droit sur le Finder montre les fenêtres et les favoris de BetterFinder. Sans icône à lui, BetterFinder n'a plus de place dans Cmd+Tab et dessine lui-même ses menus en haut de l'écran. Cmd+Q ferme ses fenêtres sans le quitter : pour cela, choisissez « Quitter BetterFinder » dans un menu. S'il est épinglé dans le Dock, retirez-le en faisant glisser son icône hors du Dock."
    }

    private var finderCaption: String {
        switch finderState {
        case .off:
            return "« Afficher dans le Finder », dans les autres apps, ouvrira BetterFinder. Les dossiers ouverts directement (double-clic, « open dossier ») aussi, si votre version de macOS le permet : macOS 27 les réserve au Finder."
        case .on:
            return "« Afficher dans le Finder », le double-clic sur un dossier dans une autre app et « open dossier » ouvrent BetterFinder. Le Finder reste lancé pour le Bureau, le Dock, la corbeille et les boîtes Ouvrir et Enregistrer."
        case .revealOnly:
            return "« Afficher dans le Finder », dans les autres apps, ouvre BetterFinder. Les dossiers ouverts directement (double-clic sur le Bureau, « open dossier ») restent au Finder : macOS refuse de changer leur app par défaut. Pour ceux-là : glissez le dossier sur l'icône de BetterFinder, ou « Ouvrir avec »."
        case .foldersOnly:
            return "Réglage incomplet : les dossiers s'ouvrent dans BetterFinder, mais pas « Afficher dans le Finder ». Décochez puis recochez pour finir."
        }
    }

    private var installedTerminals: [TerminalApp] {
        TerminalLauncher.live.installed
    }

    /// "Automatique (Ghostty)": says which terminal the automatic choice picks.
    private var automaticTerminalTitle: String {
        guard let first = installedTerminals.first else { return "Automatique" }
        return "Automatique (\(first.name))"
    }
}

/// Lets the user resize the window it is in. macOS makes the Settings window
/// a fixed size, and `windowResizability` does not change that. SwiftUI may
/// set the style of the window again, so it is watched.
private struct ResizableWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Watcher() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Watcher: NSView {
        private var observation: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = window?.observe(\.styleMask, options: [.initial]) { window, _ in
                MainActor.assumeIsolated {
                    if !window.styleMask.contains(.resizable) { window.styleMask.insert(.resizable) }
                }
            }
        }
    }
}
