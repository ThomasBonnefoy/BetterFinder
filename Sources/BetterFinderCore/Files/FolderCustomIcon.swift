import Foundation

/// The symbol or emoji the user put on a folder with the Finder's "Customize
/// Folder". macOS keeps it in an extended attribute of the folder.
public enum FolderCustomIcon: Equatable, Sendable {
    /// The name of an SF Symbol.
    case symbol(String)
    case emoji(String)

    static let attribute = "com.apple.icon.folder#S"

    /// What the attribute holds: `{"sym":"briefcase.fill"}` or `{"emoji":"🎓"}`.
    public init?(data: Data) {
        guard let values = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        if let name = values["sym"], !name.isEmpty {
            self = .symbol(name)
        } else if let emoji = values["emoji"], !emoji.isEmpty {
            self = .emoji(emoji)
        } else {
            return nil
        }
    }

    /// Nil when the folder has none, and on a network share: asking one for
    /// an attribute can block the window.
    public static func of(_ folder: URL) -> FolderCustomIcon? {
        let isLocal = (try? folder.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal ?? false
        guard isLocal else { return nil }
        let path = folder.path(percentEncoded: false)
        var buffer = [UInt8](repeating: 0, count: 512)
        let length = getxattr(path, attribute, &buffer, buffer.count, 0, 0)
        guard length > 0 else { return nil }
        return FolderCustomIcon(data: Data(buffer.prefix(length)))
    }
}
