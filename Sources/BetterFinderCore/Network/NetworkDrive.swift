import Foundation

/// A network share the user wants to keep in the sidebar, whether or not it
/// is reachable right now.
///
/// No password is ever stored here: macOS keeps credentials in the Keychain.
/// One typed in the address (`smb://user:secret@server/share`) is dropped.
public struct NetworkDrive: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    /// Name shown in the sidebar.
    public var name: String
    /// Address of the share, such as `smb://server/share`.
    public var url: URL
    /// Account to connect with. `nil` lets macOS decide (Keychain, prompt).
    public var username: String?
    /// Mount the share again by itself whenever its server becomes reachable.
    public var reconnectAutomatically: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        url: URL,
        username: String? = nil,
        reconnectAutomatically: Bool = false
    ) {
        self.id = id
        self.name = name
        self.url = Self.withoutPassword(url)
        // The account typed in the address is kept as the account to use.
        self.username = username ?? url.user(percentEncoded: false).flatMap { $0.isEmpty ? nil : $0 }
        self.reconnectAutomatically = reconnectAutomatically
    }

    /// `url` without the password of its `user:password@` part, which would
    /// otherwise be written in clear text in the drives file and shown in the
    /// sidebar. Left unchanged when it holds none.
    public static func withoutPassword(_ url: URL) -> URL {
        guard url.password(percentEncoded: false) != nil,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return url }
        components.password = nil
        return components.url ?? url
    }

    /// This drive with no password in its address, as read from a file
    /// written by an earlier version.
    func sanitized() -> NetworkDrive {
        NetworkDrive(
            id: id, name: name, url: url, username: username,
            reconnectAutomatically: reconnectAutomatically)
    }

    public var scheme: String { url.scheme?.lowercased() ?? "" }
    public var host: String { url.host()?.lowercased() ?? "" }

    /// TCP port used to check that the server answers.
    public var port: Int {
        url.port ?? Self.defaultPorts[scheme] ?? 445
    }

    /// Path of the share on the server, without leading or trailing slash.
    public var sharePath: String {
        url.path(percentEncoded: false).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    /// True when the address designates this drive's share (same protocol,
    /// server and path, whatever the letter case).
    public func pointsTo(_ address: URL) -> Bool {
        let other = NetworkDrive(name: "", url: address)
        return other.scheme == scheme
            && other.host == host
            && other.sharePath.lowercased() == sharePath.lowercased()
    }

    private static let defaultPorts: [String: Int] = [
        "smb": 445, "cifs": 445, "afp": 548, "nfs": 2049,
        "ftp": 21, "http": 80, "https": 443,
    ]

    /// Turns what the user typed into a share address. Accepts network URLs,
    /// Windows UNC paths (`\\server\share`) and a bare `server/share`, which
    /// is taken as SMB. Returns `nil` when no server and share can be read.
    public static func url(fromAddress text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let candidate: String
        if trimmed.hasPrefix("\\\\") || trimmed.contains("://") {
            candidate = trimmed
        } else if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            return nil
        } else {
            candidate = "smb://" + trimmed
        }

        let base = URL(filePath: "/")
        guard case .remote(let url) = PathParser.parse(candidate, relativeTo: base) else { return nil }
        // A server alone is not a drive: a share (or export) is needed.
        let share = url.path(percentEncoded: false).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !share.isEmpty else { return nil }
        return withoutPassword(url)
    }

    /// Default sidebar name for an address: the last folder of the share.
    public static func suggestedName(for url: URL) -> String {
        let last = url.path(percentEncoded: false)
            .split(separator: "/", omittingEmptySubsequences: true)
            .last.map(String.init)
        return last ?? url.host() ?? ""
    }
}
