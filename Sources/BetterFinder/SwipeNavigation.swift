import AppKit
import BetterFinderCore
import QuartzCore
import SwiftUI

/// Two-finger swipe sideways, anywhere in the window: back and forward in the
/// history, like in Safari and Chrome. A swipe to the right goes back.
///
/// The files follow the fingers (the sidebar stays), and a ring comes out
/// of the edge they uncover. When the fingers lift far enough, the page slides out and the
/// other one slides in; otherwise it springs back into place.
///
/// The system sends the swipe only to views that ask for it, and a table or
/// a scroll view in between would swallow the scroll events, so the view
/// listens to the window's events before they are dispatched. The page is
/// moved with the `sublayerTransform` of the column's view: the views stay
/// where they are for AppKit and SwiftUI, only their picture moves.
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

        private var recognizer = SwipeRecognizer()
        private var monitor: Any?
        /// A gesture that began over something that scrolls sideways is left
        /// to it until the fingers lift.
        private var ignoresGesture = false
        /// True while the page slides by itself: swipes wait.
        private var isAnimating = false
        /// True between the fingers touching and lifting.
        private var isTracking = false
        /// How far the page is moved now, in points.
        private var offset: CGFloat = 0
        /// The ring that shows the swipe, while it goes on.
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

        /// The view whose picture moves: the column of the files, which the
        /// split view holds. The sidebar stays where it is, like in Safari:
        /// its icons are "vibrant" and macOS stops drawing them when they
        /// are moved this way.
        private var page: NSView? {
            var view: NSView? = self
            while let current = view {
                if current.superview is NSSplitView { return current }
                view = current.superview
            }
            return window?.contentView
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
                // Three fingers, when the system is set to use them: one event
                // for the whole swipe. Positive means back, the way browsers
                // read it.
                guard !isAnimating else { return }
                let direction: SwipeDirection? = event.deltaX > 0 ? .back : event.deltaX < 0 ? .forward : nil
                if let direction, canGo(direction) { finish(direction) }
            case .scrollWheel:
                handleScroll(event)
            default:
                break
            }
        }

        private func handleScroll(_ event: NSEvent) {
            // A mouse wheel has no gesture.
            guard event.hasPreciseScrollingDeltas, !isAnimating else { return }
            // The momentum comes after the fingers lifted: if the end of the
            // gesture was missed, it ends here, so the page never stays moved.
            guard event.momentumPhase.isEmpty else {
                if isTracking { liftFingers() }
                return
            }
            if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
                recognizer.begin()
                isTracking = true
                ignoresGesture = scrollsSideways(under: event)
            }
            guard isTracking, !ignoresGesture else { return }
            // "Natural" scrolling moves the content with the fingers; the
            // other setting moves it against them.
            let sign: Double = event.isDirectionInvertedFromDevice ? 1 : -1
            recognizer.add(dx: Double(event.scrollingDeltaX) * sign, dy: Double(event.scrollingDeltaY) * sign)

            if event.phase.contains(.cancelled) {
                isTracking = false
                recognizer.end()
                springBack()
            } else if event.phase.contains(.ended) {
                liftFingers()
            } else {
                follow()
            }
        }

        /// Like Safari and Chrome: it goes when the fingers lift, if the swipe
        /// went far enough; otherwise the page goes back into place.
        private func liftFingers() {
            isTracking = false
            if let direction = recognizer.end(), canGo(direction) {
                finish(direction)
            } else {
                springBack()
            }
        }

        /// True when the scroll view under the pointer has something to scroll
        /// sideways: a wide table with its columns cut off.
        private func scrollsSideways(under event: NSEvent) -> Bool {
            // `hitTest` takes a point in the coordinates of the view's
            // superview: the window's own for its frame view.
            guard let frameView = window?.contentView?.superview else { return false }
            var view = frameView.hitTest(event.locationInWindow)
            while let current = view {
                if let scroll = current as? NSScrollView, let document = scroll.documentView {
                    return document.frame.width > scroll.contentSize.width + 1
                }
                view = current.superview
            }
            return false
        }

        // MARK: - The page follows the fingers

        /// Moves the page with the fingers, slower and slower as it goes,
        /// and shows the ring on the side it uncovers.
        private func follow() {
            guard let page else { return }
            let distance = recognizer.distance
            let direction: SwipeDirection = distance > 0 ? .back : .forward
            guard distance != 0, canGo(direction) else {
                if offset != 0 { setOffset(0) }
                indicator.hide()
                return
            }
            // Resists more and more: never more than 40 % of the width.
            let limit = page.bounds.width * 0.4
            let moved = limit * CGFloat(tanh(abs(distance) / Double(limit)))
            setOffset(distance > 0 ? moved : -moved)

            if indicator.superview !== page { indicator.attach(to: page) }
            // The ring does not move with the page, and stays at the edges
            // of the files, not under the sidebar.
            indicator.frame = convert(bounds, to: page).offsetBy(dx: -offset, dy: 0)
            indicator.update(
                progress: recognizer.progress, moved: abs(offset), isArmed: recognizer.armed != nil)
        }

        private func setOffset(_ value: CGFloat) {
            guard let layer = page?.layer else { return }
            offset = value
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.sublayerTransform = CATransform3DMakeTranslation(value, 0, 0)
            CATransaction.commit()
        }

        /// Slides the page to `value`, then calls `completion`.
        private func animateOffset(
            from start: CGFloat? = nil,
            to value: CGFloat,
            duration: CFTimeInterval,
            timing: CAMediaTimingFunctionName,
            completion: @escaping @MainActor () -> Void
        ) {
            guard let layer = page?.layer else {
                completion()
                return
            }
            let from = start.map { CATransform3DMakeTranslation($0, 0, 0) }
                ?? layer.presentation()?.sublayerTransform ?? layer.sublayerTransform
            let to = CATransform3DMakeTranslation(value, 0, 0)
            offset = value
            CATransaction.begin()
            CATransaction.setCompletionBlock {
                DispatchQueue.main.async { completion() }
            }
            let animation = CABasicAnimation(keyPath: "sublayerTransform")
            animation.fromValue = NSValue(caTransform3D: from)
            animation.toValue = NSValue(caTransform3D: to)
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: timing)
            layer.sublayerTransform = to
            layer.add(animation, forKey: "swipe")
            CATransaction.commit()
        }

        /// Not far enough: the page goes back into place.
        private func springBack() {
            indicator.hide()
            guard offset != 0 else { return }
            isAnimating = true
            animateOffset(to: 0, duration: 0.22, timing: .easeOut) { [weak self] in
                self?.isAnimating = false
            }
        }

        /// Far enough: the page leaves on the side of the swipe, the other
        /// page is shown and comes in from the other side.
        private func finish(_ direction: SwipeDirection) {
            guard let page else {
                _ = go(direction)
                return
            }
            isAnimating = true
            indicator.hide(duration: 0.12)
            let width = page.bounds.width
            let out: CGFloat = direction == .back ? width : -width
            animateOffset(to: out, duration: 0.16, timing: .easeIn) { [weak self] in
                guard let self else { return }
                _ = self.go(direction)
                // The new page starts a little off, on the other side.
                self.animateOffset(from: -out * 0.3, to: 0, duration: 0.24, timing: .easeOut) { [weak self] in
                    self?.isAnimating = false
                }
            }
        }
    }
}
