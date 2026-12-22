import AppKit
import Foundation

/// An application that can open a file.
struct OpenWithApp: Identifiable, Equatable {
    let url: URL
    let name: String
    /// The application macOS opens the file with by default.
    let isDefault: Bool

    var id: URL { url }
}

/// Finds the applications that can open a file, and opens files with one.
/// A value holding closures, so that tests can replace the system.
@MainActor
struct OpenWith {
    var applications: (URL) -> [OpenWithApp]
    var open: ([URL], URL) -> Void
    /// Every application installed, whatever it says it can open: the
    /// Finder's "All Applications".
    var allApplications: () -> [OpenWithApp] = { [] }

    /// Where applications live. The system ones are in `/System/Applications`
    /// (and Safari in a cryptex), which the open panel does not show when it
    /// starts in `/Applications`.
    static let applicationFolders: [URL] = [
        "/Applications",
        "/System/Applications",
        "/System/Cryptexes/App/System/Applications",
        NSHomeDirectory() + "/Applications",
    ].map { URL(filePath: $0, directoryHint: .isDirectory) }

    /// The applications found in `folders`, in the folders themselves and in
    /// the ones inside them (`Utilities`, a vendor's folder), by name.
    /// An application is listed once, and nothing inside it is searched.
    static func installedApplications(in folders: [URL], maxDepth: Int = 2) -> [OpenWithApp] {
        let manager = FileManager.default
        var seen = Set<String>()
        var apps: [OpenWithApp] = []
        for folder in folders {
            guard let walker = manager.enumerator(
                at: folder,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let url as URL in walker {
                if url.pathExtension == "app" {
                    let resolved = url.resolvingSymlinksInPath().path
                    if seen.insert(resolved).inserted {
                        apps.append(OpenWithApp(url: url, name: name(of: url), isDefault: false))
                    }
                } else if walker.level >= maxDepth {
                    walker.skipDescendants()
                }
            }
        }
        apps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return apps
    }

    private static func name(of app: URL) -> String {
        FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
    }

    static let live = OpenWith(
        applications: { file in
            let workspace = NSWorkspace.shared
            let defaultApp = workspace.urlForApplication(toOpen: file)
            // BetterFinder opens folders too: offering it here would only
            // show the folder again.
            let others = workspace.urlsForApplications(toOpen: file)
                .filter { $0.standardizedFileURL != Bundle.main.bundleURL.standardizedFileURL }
            var apps = others.map { url in
                OpenWithApp(
                    url: url,
                    name: name(of: url),
                    isDefault: url == defaultApp
                )
            }
            // The default first, then the others by name.
            apps.sort { lhs, rhs in
                if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return apps
        },
        open: { files, app in
            NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        },
        allApplications: { installedApplications(in: applicationFolders) }
    )
}
