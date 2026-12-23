import CoreGraphics
import Foundation
import Testing
@testable import BetterFinderCore

@Suite struct DockClickTests {
    private let both: Set<DockItem> = [.finder, .trash]

    @Test(arguments: DockItem.allCases)
    func aClickOnAWatchedIconOpensAtTheRelease(item: DockItem) {
        var click = DockClick(watching: [item])
        #expect(click.mouseDown(hasModifiers: false) { item } == .swallow)
        #expect(click.mouseUp { item } == .swallowAndOpen(item))
    }

    /// Each icon has its own setting.
    @Test func anIconThatIsNotWatchedStaysWithTheDock() {
        var click = DockClick(watching: [.trash])
        #expect(click.mouseDown(hasModifiers: false) { .finder } == .pass)
        #expect(click.mouseUp { .finder } == .pass)
        click = DockClick(watching: [.finder])
        #expect(click.mouseDown(hasModifiers: false) { .trash } == .pass)
        #expect(click.mouseUp { .trash } == .pass)
    }

    @Test func aClickElsewhereGoesThrough() {
        var click = DockClick(watching: both)
        #expect(click.mouseDown(hasModifiers: false) { nil } == .pass)
        #expect(click.mouseUp { .trash } == .pass)
    }

    @Test func releasingAwayFromTheIconCancels() {
        var click = DockClick(watching: both)
        _ = click.mouseDown(hasModifiers: false) { .trash }
        #expect(click.mouseUp { nil } == .swallow)
        #expect(click.mouseUp { .trash } == .pass)
    }

    @Test func releasingOnTheOtherIconCancels() {
        var click = DockClick(watching: both)
        _ = click.mouseDown(hasModifiers: false) { .trash }
        #expect(click.mouseUp { .finder } == .swallow)
    }

    /// Files dragged to the Trash: the press was somewhere else.
    @Test func aDropOnAnIconGoesThrough() {
        var click = DockClick(watching: both)
        _ = click.mouseDown(hasModifiers: false) { nil }
        #expect(click.mouseUp { .trash } == .pass)
    }

    @Test func aClickWithAModifierStaysWithTheDock() {
        var click = DockClick(watching: both)
        #expect(click.mouseDown(hasModifiers: true) { .finder } == .pass)
        #expect(click.mouseUp { .finder } == .pass)
    }

    /// The release of the first click was never seen.
    @Test func aNewPressForgetsTheOneBefore() {
        var click = DockClick(watching: both)
        _ = click.mouseDown(hasModifiers: false) { .trash }
        #expect(click.mouseDown(hasModifiers: false) { nil } == .pass)
        #expect(click.mouseUp { .trash } == .pass)
    }

    @Test func theIconsAreRecognized() {
        let finder = URL(string: "file:///System/Library/CoreServices/Finder.app/")
        #expect(DockItem(subrole: "AXApplicationDockItem", url: finder) == .finder)
        #expect(DockItem(subrole: "AXTrashDockItem", url: nil) == .trash)
        #expect(DockItem(subrole: "AXMinimizedWindowDockItem", url: finder) == nil)
        #expect(DockItem(subrole: "AXApplicationDockItem", url: URL(string: "file:///System/Applications/Mail.app/")) == nil)
        #expect(DockItem(subrole: "AXApplicationDockItem", url: nil) == nil)
        #expect(DockItem(subrole: nil, url: finder) == nil)
    }

    @Test func theDockIsOnlyLookedForNearTheEdges() {
        let screens = [CGRect(x: 0, y: 0, width: 1470, height: 956), CGRect(x: 1470, y: 0, width: 1680, height: 1050)]
        #expect(DockClick.mayBeOnDock(CGPoint(x: 700, y: 930), screens: screens))
        #expect(DockClick.mayBeOnDock(CGPoint(x: 10, y: 400), screens: screens))
        #expect(DockClick.mayBeOnDock(CGPoint(x: 3100, y: 400), screens: screens))
        #expect(!DockClick.mayBeOnDock(CGPoint(x: 700, y: 400), screens: screens))
        #expect(!DockClick.mayBeOnDock(CGPoint(x: 700, y: 10), screens: screens))
        #expect(!DockClick.mayBeOnDock(CGPoint(x: 700, y: 2000), screens: screens))
    }
}
