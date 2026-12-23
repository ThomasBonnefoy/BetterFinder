import AppKit
import BetterFinderCore

/// Listens to the left clicks of the whole system and keeps the ones on the
/// Finder or the Trash of the Dock from the Dock, which would have the Finder
/// answer. macOS has no setting for that.
///
/// Every click of the user waits for the answer given here, so the tap has a
/// thread of its own: BetterFinder being busy never slows the mouse down.
/// Everything but `start` and `stop` runs on that thread.
final class DockClickTap: @unchecked Sendable {
    private let onClick: @Sendable (DockItem) -> Void
    private var click: DockClick
    private var port: CFMachPort?
    private var runLoop: CFRunLoop?

    init(watching items: Set<DockItem>, onClick: @escaping @Sendable (DockItem) -> Void) {
        click = DockClick(watching: items)
        self.onClick = onClick
    }

    /// False when macOS refuses, which it does without the Accessibility
    /// permission.
    func start() -> Bool {
        let events: [CGEventType] = [.leftMouseDown, .leftMouseUp]
        guard port == nil, let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: events.reduce(0) { $0 | (1 << CGEventMask($1.rawValue)) },
            callback: { _, type, event, info in
                guard let info else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<DockClickTap>.fromOpaque(info).takeUnretainedValue()
                return tap.lets(event, of: type) ? Unmanaged.passUnretained(event) : nil
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.port = port

        let ready = DispatchSemaphore(value: 0)
        // The thread holds `self` for as long as events can come.
        let thread = Thread { [self] in
            runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(runLoop, CFMachPortCreateRunLoopSource(nil, self.port, 0), .commonModes)
            ready.signal()
            while let port = self.port, CFMachPortIsValid(port) {
                CFRunLoopRunInMode(.defaultMode, 60, false)
            }
        }
        thread.name = "Dock clicks"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    /// The tap cannot be started again: make another one.
    func stop() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        if let runLoop { CFRunLoopStop(runLoop) }
    }

    /// Whether the event goes on to where it was meant for.
    private func lets(_ event: CGEvent, of type: CGEventType) -> Bool {
        let decision: DockClick.Decision
        switch type {
        case .leftMouseDown:
            let modifiers: CGEventFlags = [.maskControl, .maskCommand, .maskAlternate, .maskShift]
            decision = click.mouseDown(hasModifiers: !event.flags.isDisjoint(with: modifiers)) {
                DockIcon.under(event.location)
            }
        case .leftMouseUp:
            decision = click.mouseUp { DockIcon.under(event.location) }
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // macOS turns off a tap that took too long once. Not without the
            // permission: clicks would wait for a tap that gets no events.
            if let port, AXIsProcessTrusted() { CGEvent.tapEnable(tap: port, enable: true) }
            return true
        default:
            return true
        }
        if case .swallowAndOpen(let item) = decision { onClick(item) }
        return decision == .pass
    }
}

/// The icons of the Dock, found through the accessibility API.
private enum DockIcon {
    /// Longest wait for the Dock's answer, in seconds. Past it, the click goes
    /// through as if BetterFinder were not there.
    private static let patience: Float = 0.25

    /// `point` has its origin at the top left of the main screen.
    static func under(_ point: CGPoint) -> DockItem? {
        guard DockClick.mayBeOnDock(point, screens: screens),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return nil }
        // The Dock first, which answers fast, then the whole screen: the Dock
        // also answers for its icons when a window or a menu covers them.
        guard let icon = item(at: point, in: AXUIElementCreateApplication(dock.processIdentifier)),
              item(at: point, in: AXUIElementCreateSystemWide()) == icon
        else { return nil }
        return icon
    }

    private static func item(at point: CGPoint, in root: AXUIElement) -> DockItem? {
        AXUIElementSetMessagingTimeout(root, patience)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &element) == .success,
              let element
        else { return nil }
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        var url: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &url)
        return DockItem(subrole: subrole as? String, url: url as? URL)
    }

    private static var screens: [CGRect] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &displays, &count)
        return displays.prefix(Int(count)).map(CGDisplayBounds)
    }
}
