import Foundation
import UniformTypeIdentifiers

/// A macOS service that can be given files, as an application or a Quick
/// Action declares it in the `NSServices` of its Info.plist.
public struct ServiceEntry: Equatable, Identifiable, Sendable {
    /// The name `NSPerformService` expects: the declared, untranslated one.
    public let menuName: String
    /// The name to show, translated when the provider translates it.
    public let title: String
    /// The application or workflow that offers it.
    public let provider: String
    /// Where that application or workflow is, to show its icon.
    public let providerPath: String
    /// The content types of the files it takes; empty when it takes any.
    public let fileTypes: [String]

    public var id: String { menuName }

    public init(menuName: String, title: String, provider: String, providerPath: String = "", fileTypes: [String]) {
        self.menuName = menuName
        self.title = title
        self.provider = provider
        self.providerPath = providerPath
        self.fileTypes = fileTypes
    }

    /// Send types that mean "the files themselves", whatever they are.
    private static let anyFileSendTypes: Set<String> = [
        "NSFilenamesPboardType", "NSURLPboardType", "public.file-url", "public.url",
    ]

    /// The services of an Info.plist that can be run on files from this
    /// application. `localize` translates a declared name.
    public static func entries(
        fromInfo info: [String: Any],
        provider: String,
        providerPath: String = "",
        localize: (String) -> String = { $0 }
    ) -> [ServiceEntry] {
        let declared = info["NSServices"] as? [[String: Any]] ?? []
        return declared.compactMap { service in
            guard let menuName = (service["NSMenuItem"] as? [String: Any])?["default"] as? String,
                  !isReservedForOthers(service["NSRequiredContext"])
            else { return nil }
            let fileTypes = service["NSSendFileTypes"] as? [String] ?? []
            let sendTypes = service["NSSendTypes"] as? [String] ?? []
            guard !fileTypes.isEmpty || !anyFileSendTypes.isDisjoint(with: sendTypes) else { return nil }
            // "Submenu/Item": only the item is shown.
            let title = localize(menuName).split(separator: "/").last.map(String.init) ?? menuName
            return ServiceEntry(
                menuName: menuName, title: title, provider: provider,
                providerPath: providerPath, fileTypes: fileTypes)
        }
    }

    /// Whether macOS only offers it inside another application.
    private static func isReservedForOthers(_ context: Any?) -> Bool {
        let contexts = context as? [[String: Any]] ?? (context as? [String: Any]).map { [$0] } ?? []
        return !contexts.isEmpty && contexts.allSatisfy { $0["NSApplicationIdentifier"] != nil }
    }

    /// Whether every one of these files is of a type the service takes.
    public func accepts(_ types: [UTType]) -> Bool {
        guard !types.isEmpty else { return false }
        guard !fileTypes.isEmpty else { return true }
        let wanted = fileTypes.compactMap { UTType($0) }
        return types.allSatisfy { type in wanted.contains { type.conforms(to: $0) } }
    }
}
