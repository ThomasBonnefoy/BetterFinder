import AppKit
import BetterFinderCore

/// The dark half circle with an arrow that comes out of the edge of the
/// files while the fingers swipe, like in Chrome: on the left for "back",
/// on the right for "forward". It grows with the swipe, so that one sees
/// what is going to happen.
///
/// It also fills the strip the files uncover as they move, with the
/// sidebar's material, so that it does not show as a black hole. It is cut
/// at its own edges: the part of the circle that would fall under the
/// translucent sidebar is not drawn.
@MainActor
final class SwipeIndicator: NSView {
    private static let diameter: CGFloat = 170
    /// How much of the circle shows when the swipe is far enough.
    private static let reach: CGFloat = 80

    private let uncovered = NSVisualEffectView()
    private let circle = NSView()
    private let arrow = NSImageView()
    private var direction: SwipeDirection = .back
    /// Identifies the hiding in progress, so that a new swipe can cancel it.
    private var hideToken = 0

    init() {
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        layer?.masksToBounds = true
        uncovered.material = .sidebar
        uncovered.blendingMode = .behindWindow
        uncovered.state = .followsWindowActiveState
        addSubview(uncovered)
        circle.wantsLayer = true
        circle.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        circle.layer?.cornerRadius = Self.diameter / 2
        addSubview(circle)
        arrow.contentTintColor = .white
        arrow.imageScaling = .scaleProportionallyUpOrDown
        addSubview(arrow)
        setDirection(.back)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Lets the events through to what is underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Lays the indicator over the whole of `host`, above everything.
    func attach(to host: NSView) {
        frame = host.bounds
        host.addSubview(self, positioned: .above, relativeTo: nil)
    }

    private func setDirection(_ new: SwipeDirection) {
        direction = new
        let name = new == .back ? "arrow.left" : "arrow.right"
        let configuration = NSImage.SymbolConfiguration(pointSize: 46, weight: .bold)
        arrow.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }

    /// Shows the swipe at `progress`: from -1 (forward, far enough) to 1
    /// (back, far enough), with the files moved `moved` points away from
    /// the edge. Less than a little of it shows nothing.
    func update(progress: Double, moved: CGFloat) {
        hideToken += 1
        alphaValue = 1
        let strip = min(max(0, moved), bounds.width)
        let stripX = progress >= 0 ? 0 : bounds.width - strip
        uncovered.frame = NSRect(x: stripX, y: 0, width: strip, height: bounds.height)
        guard abs(progress) > 0.08 else {
            circle.isHidden = true
            arrow.isHidden = true
            return
        }
        circle.isHidden = false
        arrow.isHidden = false
        let wanted: SwipeDirection = progress > 0 ? .back : .forward
        if wanted != direction { setDirection(wanted) }

        let amount = abs(progress)
        // Quick at first, then slower: the circle comes out and settles.
        let eased = 1 - pow(1 - amount, 2)
        let visible = Self.reach * eased
        let size = Self.diameter
        let centerY = bounds.midY
        let circleX = direction == .back ? visible - size : bounds.width - visible
        circle.frame = NSRect(x: circleX, y: centerY - size / 2, width: size, height: size)

        // The arrow stays in the middle of the part that shows.
        let arrowSize: CGFloat = 56
        let arrowCenterX = direction == .back ? visible / 2 : bounds.width - visible / 2
        arrow.frame = NSRect(x: arrowCenterX - arrowSize / 2, y: centerY - arrowSize / 2, width: arrowSize, height: arrowSize)
        arrow.alphaValue = CGFloat(max(0, min(1, (amount - 0.25) / 0.4)))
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
                self.removeFromSuperview()
            }
        }
    }
}
