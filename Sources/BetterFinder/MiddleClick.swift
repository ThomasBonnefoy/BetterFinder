import AppKit
import SwiftUI

extension NSEvent {
    /// The mouse's middle button (the wheel), and no other extra button.
    var isMiddleButton: Bool { buttonNumber == 2 }
}

extension View {
    /// Runs `action` on a click of the mouse wheel. Every other event goes
    /// through to the view below.
    func onMiddleClick(perform action: @escaping () -> Void) -> some View {
        overlay(MiddleClickCatcher(action: action))
    }

    /// Like a web browser: the wheel opens a folder in a new tab. Nothing
    /// happens when the row has no folder (a drive that is not connected).
    func opensInNewTabOnMiddleClick(_ folder: URL?, model: BrowserModel) -> some View {
        onMiddleClick {
            if let folder { model.openInNewTab(folder) }
        }
    }
}

private struct MiddleClickCatcher: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.action = action
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.action = action
    }

    final class CatcherView: NSView {
        var action: (() -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent,
                  event.type == .otherMouseDown || event.type == .otherMouseUp,
                  event.isMiddleButton
            else { return nil }
            return super.hitTest(point)
        }

        // Kept, so that the release comes here too.
        override func otherMouseDown(with event: NSEvent) {}

        override func otherMouseUp(with event: NSEvent) {
            if bounds.contains(convert(event.locationInWindow, from: nil)) { action?() }
        }
    }
}
