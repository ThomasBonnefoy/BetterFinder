import AppKit
import BetterFinderCore
import SwiftUI

/// Two-finger swipe sideways, anywhere in the window: back and forward in the
/// history, like in Chrome. A swipe to the right goes back. An arrow comes out
/// of the edge of the window while the fingers swipe, and the page that is
/// left slides away in the direction of the swipe.
///
/// The system sends the swipe only to views that ask for it, and a table or
/// a scroll view in between would swallow the scroll events, so the view
/// listens to the window's events before they are dispatched.
struct SwipeNavigation: NSViewRepresentable {
    /// Whether there is anywhere to go in that direction.
    let canGo: @MainActor (SwipeDirection) -> Bool
    /// Goes back or forward. Answers whether it went anywhere.
    let go: @MainActor (SwipeDirection) -> Bool

    func makeNSView(context: Context) -> SwipeView {
        let view = SwipeView()
        view.canGo = canGo
        view.go = go
        return view
    }

    func updateNSView(_ view: SwipeView, context: Context) {
        view.canGo = canGo
        view.go = go
    }

    @MainActor
    final class SwipeView: NSView {
        var canGo: @MainActor (SwipeDirection) -> Bool = { _ in false }
        var go: @MainActor (SwipeDirection) -> Bool = { _ in false }

        /// How long the page takes to slide away.
        static let slideDuration: TimeInterval = 0.28

        private var recognizer = SwipeRecognizer()
        private var monitor: Any?
        /// A gesture that began over something that scrolls sideways is left
        /// to it until the fingers lift.
        private var ignoresGesture = false
        /// The picture of the page that is sliding away, while it does.
        private var slidingPage: NSView?
        /// The arrow that shows the swipe, while it goes on.
        private let indicator = SwipeIndicator()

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

        // The monitor is removed when the view leaves its window.
        private func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// Anywhere in the window, not under a sheet.
        private func isForThisWindow(_ event: NSEvent) -> Bool {
            guard let window, event.window === window else { return false }
            return window.attachedSheet == nil
        }

        private func handle(_ event: NSEvent) {
            guard isForThisWindow(event) else { return }
            switch event.type {
            case .swipe:
                // Three fingers, when the system is set to use them. Positive
                // means back, the way browsers read it.
                if event.deltaX > 0 { navigate(.back) } else if event.deltaX < 0 { navigate(.forward) }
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
                indicator.hide(duration: 0)
            }
            guard !ignoresGesture else { return }
            // "Natural" scrolling moves the content with the fingers; the
            // other setting moves it against them.
            let sign: Double = event.isDirectionInvertedFromDevice ? 1 : -1
            _ = recognizer.add(dx: Double(event.scrollingDeltaX) * sign, dy: Double(event.scrollingDeltaY) * sign)
            if event.phase.contains(.cancelled) {
                recognizer.end()
                indicator.hide()
            } else if event.phase.contains(.ended) {
                // Like Chrome: it goes when the fingers lift, if the swipe
                // went far enough.
                if let direction = recognizer.end() {
                    navigate(direction)
                } else {
                    indicator.hide()
                }
            } else {
                showProgress()
            }
        }

        /// Shows how far the swipe has gone, unless there is nowhere to go.
        private func showProgress() {
            let progress = recognizer.progress
            guard slidingPage == nil, let host = window?.contentView,
                  progress != 0, canGo(progress > 0 ? .back : .forward)
            else {
                indicator.hide()
                return
            }
            if indicator.superview !== host { indicator.attach(to: host) }
            indicator.update(progress: progress)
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

        // MARK: - Going and sliding

        private func navigate(_ direction: SwipeDirection) {
            // One page at a time: a swipe during the slide is not another.
            guard slidingPage == nil else { return }
            guard let host = window?.contentView else {
                _ = go(direction)
                return
            }
            // The picture is taken before going: afterwards the window shows
            // the other page.
            let area = host.bounds
            let picture = Self.picture(of: host, in: area)
            guard go(direction) else {
                indicator.hide()
                return
            }
            if let picture { slide(picture, over: area, in: host, direction: direction) }
        }

        /// A picture of a part of a view, as it looks now.
        static func picture(of view: NSView, in area: NSRect) -> NSImage? {
            guard area.width > 1, area.height > 1,
                  let rep = view.bitmapImageRepForCachingDisplay(in: area)
            else { return nil }
            view.cacheDisplay(in: area, to: rep)
            let image = NSImage(size: area.size)
            image.addRepresentation(rep)
            return image
        }

        /// Lays the picture of the page that was shown over the window and
        /// slides it out: to the right after a "back", to the left after a
        /// "forward". The page that is shown now appears from under it.
        private func slide(_ picture: NSImage, over area: NSRect, in host: NSView, direction: SwipeDirection) {
            // Clips the picture to the area, so that it does not slide over
            // the sidebar.
            let clip = NSView(frame: area)
            clip.wantsLayer = true
            clip.layer?.masksToBounds = true
            let page = NSImageView(frame: NSRect(origin: .zero, size: area.size))
            page.image = picture
            page.imageScaling = .scaleNone
            page.wantsLayer = true
            clip.addSubview(page)
            host.addSubview(clip, positioned: .above, relativeTo: nil)
            slidingPage = clip
            // The arrow stays above the page and goes away with it.
            indicator.attach(to: host)
            indicator.update(progress: direction == .back ? 1 : -1)
            indicator.hide(duration: Self.slideDuration)

            let distance = direction == .back ? area.width : -area.width
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.slideDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                page.animator().setFrameOrigin(NSPoint(x: distance, y: 0))
                page.animator().alphaValue = 0.4
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    clip.removeFromSuperview()
                    self?.slidingPage = nil
                }
            }
        }
    }
}
