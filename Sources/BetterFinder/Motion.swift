import AppKit
import QuartzCore
import SwiftUI

/// The movements of the app, in one place: how long they take, along which
/// curve, and when there is none.
@MainActor
enum Motion {
    /// "Reduce motion" in the accessibility settings of macOS: nothing slides
    /// or grows, things change at once.
    static var isReduced: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    // MARK: - Files

    /// Files that appear, go away or change place.
    static let files: TimeInterval = 0.25
    /// Past this many files that move at once, the list is drawn again: one
    /// could not follow them, and it would only be slow.
    static let mostFiles = 400

    /// How long the folder one leaves stays on screen while the next one is
    /// read, so that the page does not blink.
    static let heldPage: TimeInterval = 0.15
    /// A folder that takes longer than this to read shows a spinner.
    static let spinnerDelay: TimeInterval = 0.3

    /// The icon of a file that opens grows and fades.
    static let opening: TimeInterval = 0.25

    // MARK: - Window

    /// The information panel that comes and goes.
    static var panel: Animation? { isReduced ? nil : .easeInOut(duration: 0.25) }
    /// From the list to the icons and back.
    static var viewMode: Animation? { isReduced ? nil : .easeInOut(duration: 0.2) }
    /// Rows of the sidebar that appear, go away or change place.
    static var sidebar: Animation? { isReduced ? nil : .easeInOut(duration: 0.25) }

    /// Runs AppKit changes as one movement.
    static func animate(_ duration: TimeInterval, _ changes: () -> Void, completion: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            context.allowsImplicitAnimation = true
            changes()
        } completionHandler: {
            MainActor.assumeIsolated { completion?() }
        }
    }
}
