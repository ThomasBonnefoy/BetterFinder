import CoreGraphics
import Testing
@testable import BetterFinderCore

@Suite struct DockTrashClickTests {
    @Test func aClickOnTheTrashOpensItAtTheRelease() {
        var click = DockTrashClick()
        #expect(click.mouseDown(hasModifiers: false) { true } == .swallow)
        #expect(click.mouseUp { true } == .swallowAndOpen)
    }

    @Test func aClickElsewhereGoesThrough() {
        var click = DockTrashClick()
        #expect(click.mouseDown(hasModifiers: false) { false } == .pass)
        #expect(click.mouseUp { true } == .pass)
    }

    @Test func releasingAwayFromTheTrashCancels() {
        var click = DockTrashClick()
        _ = click.mouseDown(hasModifiers: false) { true }
        #expect(click.mouseUp { false } == .swallow)
        #expect(click.mouseUp { true } == .pass)
    }

    /// Files dragged to the Trash: the press was somewhere else.
    @Test func aDropOnTheTrashGoesThrough() {
        var click = DockTrashClick()
        _ = click.mouseDown(hasModifiers: false) { false }
        #expect(click.mouseUp { true } == .pass)
    }

    @Test func aClickWithAModifierStaysWithTheDock() {
        var click = DockTrashClick()
        #expect(click.mouseDown(hasModifiers: true) { true } == .pass)
        #expect(click.mouseUp { true } == .pass)
    }

    /// The release of the first click was never seen.
    @Test func aNewPressForgetsTheOneBefore() {
        var click = DockTrashClick()
        _ = click.mouseDown(hasModifiers: false) { true }
        #expect(click.mouseDown(hasModifiers: false) { false } == .pass)
        #expect(click.mouseUp { true } == .pass)
    }

    @Test func theDockIsOnlyLookedForNearTheEdges() {
        let screens = [CGRect(x: 0, y: 0, width: 1470, height: 956), CGRect(x: 1470, y: 0, width: 1680, height: 1050)]
        #expect(DockTrashClick.mayBeOnDock(CGPoint(x: 700, y: 930), screens: screens))
        #expect(DockTrashClick.mayBeOnDock(CGPoint(x: 10, y: 400), screens: screens))
        #expect(DockTrashClick.mayBeOnDock(CGPoint(x: 3100, y: 400), screens: screens))
        #expect(!DockTrashClick.mayBeOnDock(CGPoint(x: 700, y: 400), screens: screens))
        #expect(!DockTrashClick.mayBeOnDock(CGPoint(x: 700, y: 10), screens: screens))
        #expect(!DockTrashClick.mayBeOnDock(CGPoint(x: 700, y: 2000), screens: screens))
    }
}
