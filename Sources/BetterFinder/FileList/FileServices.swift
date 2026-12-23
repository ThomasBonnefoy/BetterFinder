import AppKit

/// The macOS Services ("Uninstall with Pearcleaner", "Unarchive", Quick
/// Actions…): the file list hands them its selection, and AppKit then adds
/// them to its right-click menu and to the application menu.
///
/// The Finder Sync extensions of other applications are not part of this:
/// only the Finder can load them.
@MainActor
enum FileServices {
    static let sendTypes: [NSPasteboard.PasteboardType] = [
        .fileURL,
        NSPasteboard.PasteboardType("NSFilenamesPboardType"),
    ]

    static func register() {
        NSApp.registerServicesMenuSendTypes(sendTypes, returnTypes: [])
    }

    /// Whether a list with this selection can feed a service. Nothing comes
    /// back from a service: files are sent, never received.
    static func accepts(
        send sendType: NSPasteboard.PasteboardType?,
        return returnType: NSPasteboard.PasteboardType?,
        selection: [URL]
    ) -> Bool {
        guard returnType == nil, let sendType else { return false }
        return sendTypes.contains(sendType) && !selection.isEmpty
    }

    static func write(_ selection: [URL], to pasteboard: NSPasteboard) -> Bool {
        guard !selection.isEmpty else { return false }
        pasteboard.clearContents()
        return pasteboard.writeObjects(selection.map { $0 as NSURL })
    }
}
