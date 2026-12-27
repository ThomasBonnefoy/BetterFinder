import CoreGraphics
import Testing
@testable import BetterFinderCore

@Suite struct MenuBarLayoutTests {
    /// The built-in display of a MacBook Air, in points.
    private let notch: ClosedRange<CGFloat> = 645.5...824.5

    @Test func titlesFollowEachOtherAfterTheAppleMenu() {
        let layout = MenuBarLayout(widths: [100, 60, 80])
        #expect(layout.titles.map(\.x) == [43, 143, 203])
        #expect(layout.end == 283)
    }

    @Test func theBarHidesLongerMenusBelow() {
        #expect(MenuBarLayout(widths: [100], hiding: [100, 60, 80]).end == 283)
        #expect(MenuBarLayout(widths: [100, 60, 80], hiding: [100]).end == 283)
    }

    @Test func theBarGoesUpToTheNotch() {
        #expect(MenuBarLayout(widths: [100], notch: notch).end == 645.5)
    }

    /// As macOS does with the menus of Opera, whose last title is past the notch.
    @Test func aTitleThatReachesTheNotchGoesPastIt() {
        let layout = MenuBarLayout(widths: [300, 290, 67, 48], notch: notch)
        #expect(layout.titles.map(\.x) == [43, 343, 833.5, 900.5])
        #expect(MenuBarLayout(widths: [100], hiding: [300, 290, 67, 48], notch: notch).end == 948.5)
    }

    @Test func findsTheTitleUnderTheMouse() {
        let layout = MenuBarLayout(widths: [100, 60])
        #expect(layout.title(at: 42) == nil)
        #expect(layout.title(at: 43) == 0)
        #expect(layout.title(at: 143) == 1)
        #expect(layout.title(at: 203) == nil)
    }

    @Test func aBarWithoutTitlesIsEmpty() {
        #expect(MenuBarLayout(widths: []).end == MenuBarLayout.start)
    }
}

@Suite struct MenuBarTrackingTests {
    private func next(
        _ tracking: inout MenuBarTracking, from open: Int, hovered: Int? = nil,
        arrow: MenuBarTracking.Arrow? = nil, highlight: MenuBarTracking.Highlight = .item
    ) -> Int? {
        tracking.next(from: open, count: 3, hovered: hovered, arrow: arrow, highlight: highlight)
    }

    @Test func slidingOntoAnotherTitleOpensItsMenu() {
        var tracking = MenuBarTracking(hovered: 0)
        #expect(next(&tracking, from: 0, hovered: 0) == nil)
        #expect(next(&tracking, from: 0, hovered: 1) == 1)
        #expect(next(&tracking, from: 1, hovered: 1) == nil)
    }

    @Test func goingDownIntoTheMenuKeepsItOpen() {
        var tracking = MenuBarTracking(hovered: 0)
        #expect(next(&tracking, from: 0, hovered: nil) == nil)
        #expect(next(&tracking, from: 0, hovered: 0) == nil)
    }

    @Test func theArrowsGoRoundTheBar() {
        var tracking = MenuBarTracking(hovered: nil)
        #expect(next(&tracking, from: 2, arrow: .right) == 0)
        #expect(next(&tracking, from: 0) == nil)
        #expect(next(&tracking, from: 0, arrow: .left) == 2)
    }

    @Test func aKeyThatStaysDownCountsOnce() {
        var tracking = MenuBarTracking(hovered: nil)
        #expect(next(&tracking, from: 0, arrow: .right) == 1)
        #expect(next(&tracking, from: 1, arrow: .right) == nil)
    }

    /// The mouse has not moved: it is still on the title the arrow left.
    @Test func theMouseLeftBehindByTheArrowsDoesNotComeBack() {
        var tracking = MenuBarTracking(hovered: 0)
        #expect(next(&tracking, from: 0, hovered: 0, arrow: .right) == 1)
        #expect(next(&tracking, from: 1, hovered: 0) == nil)
    }

    @Test func theRightArrowGoesIntoASubmenuFirst() {
        var tracking = MenuBarTracking(hovered: nil)
        #expect(next(&tracking, from: 0, highlight: .submenuItem) == nil)
        #expect(next(&tracking, from: 0, arrow: .right, highlight: .itemInSubmenu) == nil)
        #expect(next(&tracking, from: 0, highlight: .itemInSubmenu) == nil)
        #expect(next(&tracking, from: 0, arrow: .right, highlight: .itemInSubmenu) == 1)
    }

    /// macOS may still tell of the item highlighted in the submenu once it is
    /// closed, or not.
    @Test(arguments: [MenuBarTracking.Highlight.itemInSubmenu, .submenuItem])
    func theLeftArrowComesOutOfASubmenuFirst(told: MenuBarTracking.Highlight) {
        var tracking = MenuBarTracking(hovered: nil)
        #expect(next(&tracking, from: 1, highlight: .itemInSubmenu) == nil)
        #expect(next(&tracking, from: 1, arrow: .left, highlight: told) == nil)
        #expect(next(&tracking, from: 1, highlight: told) == nil)
        #expect(next(&tracking, from: 1, arrow: .left, highlight: told) == 0)
    }

    @Test func aSubmenuCanBeGoneIntoAgain() {
        var tracking = MenuBarTracking(hovered: nil)
        #expect(next(&tracking, from: 1, highlight: .itemInSubmenu) == nil)
        #expect(next(&tracking, from: 1, arrow: .left, highlight: .itemInSubmenu) == nil)
        #expect(next(&tracking, from: 1, highlight: .itemInSubmenu) == nil)
        #expect(next(&tracking, from: 1, arrow: .right, highlight: .itemInSubmenu) == nil)
        #expect(next(&tracking, from: 1, highlight: .itemInSubmenu) == nil)
        #expect(next(&tracking, from: 1, arrow: .left, highlight: .itemInSubmenu) == nil)
    }
}
