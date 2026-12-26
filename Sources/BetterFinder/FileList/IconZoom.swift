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

/// The copy of an icon that grows and fades over the window.
private final class OpeningIcon: NSImageView {
    private static let growth: CGFloat = 3

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static func show(_ spot: IconSpot) {
        guard let content = spot.view.window?.contentView else { return }
        let icon = OpeningIcon()
        icon.image = spot.image
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.unregisterDraggedTypes()
        icon.setAccessibilityElement(false)
        let start = spot.view.convert(spot.rect, to: content)
        icon.frame = start
        content.addSubview(icon, positioned: .above, relativeTo: nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.opening
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            icon.animator().frame = start.insetBy(
                dx: -start.width * (growth - 1) / 2, dy: -start.height * (growth - 1) / 2)
            icon.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { icon.removeFromSuperview() }
        }
    }
}

extension NSScrollView {
    /// Back to the start of the content, margins included.
    func scrollToTop() {
        contentView.scroll(to: NSPoint(x: contentView.bounds.minX, y: -contentInsets.top))
        reflectScrolledClipView(contentView)
    }
}
