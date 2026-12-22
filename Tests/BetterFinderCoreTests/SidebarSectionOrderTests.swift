import Testing
@testable import BetterFinderCore

@Suite struct SidebarSectionOrderTests {
    @Test func nothingSavedGivesTheStandardOrder() {
        #expect(SidebarSectionOrder().sections == [.computer, .favorites, .drives, .places])
    }

    @Test func aSavedOrderIsReadBackAndCompleted() {
        #expect(SidebarSectionOrder("places,unknown,places").sections == [.computer, .places, .favorites, .drives])
    }

    @Test func sectionsMoveUpAndDownWithinTheList() {
        var order = SidebarSectionOrder()
        order.move(.drives, by: -1)
        #expect(order.saved == "computer,drives,favorites,places")
        order.move(.computer, by: 1)
        #expect(order.saved == "drives,computer,favorites,places")
        #expect(!order.canMove(.drives, by: -1))
        order.move(.drives, by: -1)
        #expect(order.saved == "drives,computer,favorites,places")
    }

    @Test func aDroppedSectionTakesThePlaceOfTheTarget() {
        var order = SidebarSectionOrder()
        order.move(.places, onto: .favorites)
        #expect(order.sections == [.computer, .places, .favorites, .drives])
        order.move(.places, onto: .drives)
        #expect(order.sections == [.computer, .favorites, .drives, .places])
    }
}
