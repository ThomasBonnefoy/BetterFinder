import AppKit
import BetterFinderCore

/// The ring that comes out of the edge of the files while the fingers swipe:
/// on the left for "back", on the right for "forward". It fills up as they
/// go, and takes the accent color once they can lift: the page will change.
///
/// It also fills the strip the files uncover as they move, with the
/// sidebar's material, so that it does not show as a black hole. It is cut
/// at its own edges: the part of the ring that would fall under the
/// translucent sidebar is not drawn.
@MainActor
final class SwipeIndicator: NSView {
    private static let radius: CGFloat = 20
    private static let ringWidth: CGFloat = 3
    private static let chevronWidth: CGFloat = 2.6
    /// Less of a swipe than this shows nothing.
    private static let start = 0.04

    private let uncovered = NSVisualEffectView()
    /// Holds the ring, above the strip.
    private let canvas = NSView()
    /// The ring and its chevron, around their center.
    private let mark = CALayer()
    private let track = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let chevron = CAShapeLayer()
    /// Identifies the hiding in progress, so that a new swipe can cancel it.
    private var hideToken = 0
    /// True when the page changes if the fingers lift now.
    private(set) var isArmed = false

    init() {
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        layer?.masksToBounds = true
        uncovered.material = .sidebar
        uncovered.blendingMode = .behindWindow
        uncovered.state = .followsWindowActiveState
        addSubview(uncovered)

        canvas.autoresizingMask = [.width, .height]
        canvas.wantsLayer = true
        addSubview(canvas)
        canvas.layer?.addSublayer(mark)
        mark.isHidden = true
        for shape in [track, ring, chevron] {
            shape.fillColor = nil
            shape.lineCap = .round
            shape.lineJoin = .round
            mark.addSublayer(shape)
        }

        // From the top, turning the way the page goes.
        let circle = CGMutablePath()
        circle.addArc(
            center: .zero, radius: Self.radius,
            startAngle: .pi / 2, endAngle: .pi / 2 + 2 * .pi, clockwise: false)
        track.path = circle
        track.lineWidth = Self.ringWidth
        ring.path = circle
        ring.lineWidth = Self.ringWidth
        ring.strokeEnd = 0
        // It points to the left: the other way, the whole mark is mirrored.
        let point = CGMutablePath()
        point.addLines(between: [CGPoint(x: 3, y: 7), CGPoint(x: -4, y: 0), CGPoint(x: 3, y: -7)])
        chevron.path = point
        chevron.lineWidth = Self.chevronWidth
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Lets the events through to what is underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Lays the indicator over the whole of `host`, above everything.
    func attach(to host: NSView) {
        frame = host.bounds
        host.addSubview(self, positioned: .above, relativeTo: nil)
    }

    /// Where the ring is, `nil` when it does not show.
    var ringCenter: CGPoint? { mark.isHidden ? nil : mark.position }
    /// How much of the ring is filled, from 0 to 1.
    var ringFill: CGFloat { ring.strokeEnd }

    /// Shows the swipe at `progress`: from -1 (forward, far enough) to 1
    /// (back, far enough), with the files moved `moved` points away from
    /// the edge. Less than a little of it shows nothing.
    func update(progress: Double, moved: CGFloat, isArmed armed: Bool) {
        hideToken += 1
        alphaValue = 1
        let isBack = progress >= 0
        let strip = min(max(0, moved), bounds.width)
        uncovered.frame = NSRect(x: isBack ? 0 : bounds.width - strip, y: 0, width: strip, height: bounds.height)

        // It follows the fingers: no movement of its own.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let amount = min(1, abs(progress))
        mark.isHidden = amount <= Self.start
        guard !mark.isHidden else {
            isArmed = false
            return
        }
        // Quick at first, then slower: it comes out of the edge and settles
        // in the middle of the strip.
        let eased = 1 - pow(1 - amount, 2)
        let half = Self.radius + Self.ringWidth / 2
        let inset = -half + (half + moved / 2) * eased
        mark.position = CGPoint(x: isBack ? inset : bounds.width - inset, y: bounds.midY)
        mark.transform = CATransform3DMakeScale(isBack ? 1 : -1, 1, 1)
        mark.opacity = Float(min(1, amount / 0.35))
        mark.contentsScale = window?.backingScaleFactor ?? 2
        ring.strokeEnd = amount

        if armed, !isArmed, !Motion.isReduced { pop() }
        isArmed = armed
        effectiveAppearance.performAsCurrentDrawingAppearance {
            track.strokeColor = NSColor.labelColor.withAlphaComponent(0.18).cgColor
            ring.strokeColor = NSColor.controlAccentColor.cgColor
            chevron.strokeColor = (armed ? NSColor.controlAccentColor : .labelColor).cgColor
        }
    }

    /// A small beat when the swipe has gone far enough.
    private func pop() {
        // On the shapes: the mark itself is mirrored for "forward".
        for shape in [track, ring, chevron] {
            let beat = CAKeyframeAnimation(keyPath: "transform.scale")
            beat.values = [1, 1.12, 1]
            beat.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn)]
            beat.duration = 0.22
            shape.add(beat, forKey: "pop")
        }
    }

    /// Takes the indicator away, softly, and out of the window.
    func hide(duration: TimeInterval = 0.18) {
        hideToken += 1
        let token = hideToken
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.hideToken == token else { return }
                self.isArmed = false
                self.removeFromSuperview()
            }
        }
    }
}
