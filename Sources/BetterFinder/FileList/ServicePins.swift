import AppKit
import BetterFinderCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// The services of this Mac, read from the applications and Quick Actions
/// that declare them: macOS has no public list of them.
enum ServiceCatalog {
    static func load() -> [ServiceEntry] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folders = [
            "/Applications", "/Applications/Utilities",
            "/System/Applications", "/System/Applications/Utilities",
            "/System/Library/CoreServices", "\(home)/Applications",
            "\(home)/Library/Services", "/Library/Services", "/System/Library/Services",
        ]
        var seen: Set<String> = []
        return folders
            .flatMap { folder in
                let url = URL(fileURLWithPath: folder, isDirectory: true)
                return (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
            }
            .filter { ["app", "workflow", "service"].contains($0.pathExtension) }
            .flatMap(entries)
            .filter { seen.insert($0.menuName).inserted }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private static func entries(of url: URL) -> [ServiceEntry] {
        guard let data = try? Data(contentsOf: url.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return [] }
        let bundle = Bundle(url: url)
        return ServiceEntry.entries(
            fromInfo: info,
            provider: url.deletingPathExtension().lastPathComponent,
            providerPath: url.path,
            localize: { bundle?.localizedString(forKey: $0, value: $0, table: "ServicesMenu") ?? $0 }
        )
    }
}

/// The services the user chose to see right in the right-click menu.
@MainActor
@Observable
final class ServicePinStore {
    static let shared = ServicePinStore()

    /// Settings key: the declared names of the pinned services.
    static let defaultsKey = "PinnedServices"

    private(set) var pinned: [String]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var cache: [ServiceEntry]?
    @ObservationIgnored private let load: () -> [ServiceEntry]

    init(defaults: UserDefaults = .standard, load: @escaping () -> [ServiceEntry] = ServiceCatalog.load) {
        self.defaults = defaults
        self.load = load
        pinned = defaults.stringArray(forKey: Self.defaultsKey) ?? []
    }

    /// Every service that takes files, read once until `refresh`.
    var all: [ServiceEntry] {
        if let cache { return cache }
        let loaded = load()
        cache = loaded
        return loaded
    }

    func refresh() { cache = nil }

    func setPinned(_ isPinned: Bool, _ menuName: String) {
        pinned.removeAll { $0 == menuName }
        if isPinned { pinned.append(menuName) }
        defaults.set(pinned, forKey: Self.defaultsKey)
    }

    /// The pinned services that take these files, in the order pinned.
    func pinned(for urls: [URL]) -> [ServiceEntry] {
        guard !pinned.isEmpty else { return [] }
        let types = urls.map { url in
            (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? .item
        }
        return pinned.compactMap { name in all.first { $0.menuName == name } }
            .filter { $0.accepts(types) }
    }

    /// Runs a service on files, the way the Services menu would.
    func perform(_ menuName: String, on urls: [URL]) {
        let pasteboard = NSPasteboard.withUniqueName()
        guard FileServices.write(urls, to: pasteboard), NSPerformService(menuName, pasteboard) else {
            NSSound.beep()
            return
        }
    }
}

/// Settings sheet: which services appear right in the right-click menu.
struct PinnedServicesSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store = ServicePinStore.shared
    @State private var services: [ServiceEntry] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Services affichés au clic droit")
                .font(.headline)
            Text("Les services cochés apparaissent directement dans le menu, quand ils acceptent les fichiers choisis. Les autres restent dans « Services ». Leur nom est celui que donne leur application.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List(services) { service in
                Toggle(isOn: Binding(
                    get: { store.pinned.contains(service.menuName) },
                    set: { store.setPinned($0, service.menuName) }
                )) {
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: service.providerPath))
                            .resizable()
                            .frame(width: 24, height: 24)
                        VStack(alignment: .leading) {
                            Text(verbatim: service.title)
                            Text(verbatim: service.provider)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .toggleStyle(.checkbox)
            }
            .frame(height: 320)
            HStack {
                Spacer()
                Button("Terminé") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            store.refresh()
            services = store.all
        }
    }
}
