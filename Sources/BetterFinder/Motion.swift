import AppKit
import QuartzCore
import SwiftUI

/// The movements of the app, in one place: how long they take, along which
/// curve, and when there is none.
///
/// They are the Finder's, measured frame by frame on macOS 27.3. What the
/// Finder does at once is done at once here too: sorting, changing the icons
/// of the icon view, going from the list to the icons, opening a folder.
@MainActor
enum Motion {
    /// "Reduce motion" in the accessibility settings of macOS: nothing slides
    /// or grows, things change at once.
    static var isReduced: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    // MARK: - Files

    /// Rows of the details list that appear, go away or change place.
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
    static let opening: TimeInterval = 0.2
    /// How many times its size it reaches.
    static let openingGrowth: CGFloat = 2.5

    // MARK: - Window

    /// The information panel that comes and goes.
    static var panel: Animation? { isReduced ? nil : .easeInOut(duration: panelDuration) }
    static let panelDuration: TimeInterval = 0.25
    /// Rows of the sidebar that appear, go away or change place.
    static var sidebar: Animation? { isReduced ? nil : .easeInOut(duration: 0.2) }
    /// The most a click waits for the content of the folder it unfolds.
    static let unfoldingWait: TimeInterval = 0.08

    /// Runs AppKit changes as one movement. Not with
    /// `allowsImplicitAnimation`: a table then shows its new rows, and hides
    /// the ones that go, before they slide.
    static func animate(_ duration: TimeInterval, _ changes: () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            changes()
        }
    }
}
