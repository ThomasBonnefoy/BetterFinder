import AppKit
import Quartz

/// The icon of a file as it is on screen: what Quick Look grows out of, and
/// what grows when the file opens.
@MainActor
struct IconSpot {
    let image: NSImage
    /// The view that draws it, and where in this view.
    let view: NSView
    let rect: NSRect

    /// `nil` when the icon is not on screen: scrolled away, or not drawn.
    init?(_ view: NSImageView?) {
        guard let view, let image = view.image, image.size.width > 0, image.size.height > 0,
              view.window != nil, view.visibleRect.width > 0,
              view.visibleRect.height > view.bounds.height / 2
        else { return nil }
        self.image = image
        self.view = view
        // The picture keeps its proportions inside the view.
        let bounds = view.bounds
        let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        rect = NSRect(
            x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
            width: size.width, height: size.height
        )
    }

    var frameOnScreen: NSRect {
        guard let window = view.window else { return .zero }
        return window.convertToScreen(view.convert(rect, to: nil))
    }
}

/// A view that knows where the icon of each of its files is.
@MainActor
protocol IconLocating: AnyObject {
    func iconSpot(of url: URL) -> IconSpot?
}

extension IconLocating {
    /// Where the Quick Look panel comes from and goes back to. Zero makes it
    /// fade instead.
    func quickLookFrame(of item: (any QLPreviewItem)?) -> NSRect {
        guard !Motion.isReduced, let url = item?.previewItemURL else { return .zero }
        return iconSpot(of: BrowserModel.normalized(url))?.frameOnScreen ?? .zero
    }

    func quickLookImage(of item: (any QLPreviewItem)?) -> NSImage? {
        guard let url = item?.previewItemURL else { return nil }
        return iconSpot(of: BrowserModel.normalized(url))?.image
    }

    /// Files were asked to open: their icons grow and fade, like in the
    /// Finder, as the other app may take a while to show up.
    func showOpening(of urls: [URL]) {
        guard !Motion.isReduced else { return }
        // More would be a firework.
        for url in urls.prefix(12) {
            iconSpot(of: url).map(OpeningIcon.show)
        }
    }
}

/// The copy of an icon that grows and fades. In a window of its own, above
/// the others: the app that opens may already cover this one.
@MainActor
private enum OpeningIcon {
    static func show(_ spot: IconSpot) {
        let start = spot.frameOnScreen
        guard start.width > 0 else { return }
        let extra = (Motion.openingGrowth - 1) / 2
        let end = start.insetBy(dx: -start.width * extra, dy: -start.height * extra)

        let panel = NSPanel(
            contentRect: end, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.level = .floating
        panel.collectionBehavior = [.transient, .ignoresCycle]

        let host = NSView(frame: NSRect(origin: .zero, size: end.size))
        host.wantsLayer = true
        let icon = CALayer()
        icon.frame = host.bounds
        icon.contentsGravity = .resizeAspect
        // Drawn for its largest size, so that it stays sharp.
        let scale = spot.view.window?.backingScaleFactor ?? 2
        icon.contentsScale = scale
        icon.contents = spot.image.layerContents(forContentsScale: scale * Motion.openingGrowth)
        icon.opacity = 0
        host.layer?.addSublayer(icon)
        panel.contentView = host
        panel.orderFrontRegardless()

        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 1 / Motion.openingGrowth
        grow.toValue = 1
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let both = CAAnimationGroup()
        both.animations = [grow, fade]
        both.duration = Motion.opening
        both.timingFunction = CAMediaTimingFunction(name: .linear)
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            MainActor.assumeIsolated { panel.close() }
        }
        icon.add(both, forKey: "opening")
        CATransaction.commit()
    }
}

extension NSScrollView {
    /// Back to the start of the content, margins included.
    func scrollToTop() {
        contentView.scroll(to: NSPoint(x: contentView.bounds.minX, y: -contentInsets.top))
        reflectScrolledClipView(contentView)
    }
}
