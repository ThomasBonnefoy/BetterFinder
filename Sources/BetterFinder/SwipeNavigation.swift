import AppKit
import BetterFinderCore
import SwiftUI

/// Two-finger swipe sideways over the file list: back and forward in the
/// history, like in Chrome. A swipe to the right goes back.
///
/// The system sends the swipe only to views that ask for it, and a table or
/// a scroll view in between would swallow the scroll events, so the view
/// listens to the window's events before they are dispatched.
struct SwipeNavigation: NSViewRepresentable {
    let back: @MainActor () -> Void
    let forward: @MainActor () -> Void

    func makeNSView(context: Context) -> SwipeView {
        let view = SwipeView()
        view.back = back
        view.forward = forward
        return view
    }

    func updateNSView(_ view: SwipeView, context: Context) {
        view.back = back
        view.forward = forward
    }

    @MainActor
    final class SwipeView: NSView {
        var back: @MainActor () -> Void = {}
        var forward: @MainActor () -> Void = {}

        private var recognizer = SwipeRecognizer()
        private var monitor: Any?
        /// A gesture that began over something that scrolls sideways is left
        /// to it until the fingers lift.
        private var ignoresGesture = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .swipe]) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
                return event
            }
        }

        // The monitor is removed when the view leaves its window; a view
        // that is freed without leaving is not possible for a window child.
        private func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func isOverView(_ event: NSEvent) -> Bool {
            guard let window, event.window === window else { return false }
            return bounds.contains(convert(event.locationInWindow, from: nil))
        }

        private func handle(_ event: NSEvent) {
            guard isOverView(event) else { return }
            switch event.type {
            case .swipe:
                // Three fingers, when the system is set to use them. Positive
                // means back, the way browsers read it.
                if event.deltaX > 0 { back() } else if event.deltaX < 0 { forward() }
            case .scrollWheel:
                handleScroll(event)
            default:
                break
            }
        }

        private func handleScroll(_ event: NSEvent) {
            // A mouse wheel has no gesture; the momentum after the fingers
            // left is not part of it either.
            guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return }
            if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
                recognizer.begin()
                ignoresGesture = scrollsSideways(under: event)
            }
            guard !ignoresGesture else { return }
            // "Natural" scrolling moves the content with the fingers; the
            // other setting moves it against them.
            let sign: Double = event.isDirectionInvertedFromDevice ? 1 : -1
            let answer = recognizer.add(dx: Double(event.scrollingDeltaX) * sign, dy: Double(event.scrollingDeltaY) * sign)
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                recognizer.end()
            }
            switch answer {
            case .back: back()
            case .forward: forward()
            case nil: break
            }
        }

        /// True when the scroll view under the pointer has something to scroll
        /// sideways: a wide table with its columns cut off.
        private func scrollsSideways(under event: NSEvent) -> Bool {
            guard let content = window?.contentView else { return false }
            var view = content.hitTest(content.convert(event.locationInWindow, from: nil))
            while let current = view {
                if let scroll = current as? NSScrollView, let document = scroll.documentView {
                    return document.frame.width > scroll.contentSize.width + 1
                }
                view = current.superview
            }
            return false
        }
    }
}
