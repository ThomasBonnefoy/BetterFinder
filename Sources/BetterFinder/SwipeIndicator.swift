import AppKit
import BetterFinderCore

/// The dark half circle with an arrow that comes out of the edge of the
/// window while the fingers swipe, like in Chrome: on the left for "back",
/// on the right for "forward". It grows with the swipe, so that one sees
/// what is going to happen.
@MainActor
final class SwipeIndicator: NSView {
    private static let diameter: CGFloat = 170
    /// How much of the circle shows when the swipe is far enough.
    private static let reach: CGFloat = 80

    private let circle = NSView()
    private let arrow = NSImageView()
    private var direction: SwipeDirection = .back
    /// Identifies the hiding in progress, so that a new swipe can cancel it.
    private var hideToken = 0

    init() {
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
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
    /// (back, far enough). Less than a little of it shows nothing.
    func update(progress: Double) {
        guard abs(progress) > 0.08 else {
            hide()
            return
        }
        hideToken += 1
        alphaValue = 1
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
