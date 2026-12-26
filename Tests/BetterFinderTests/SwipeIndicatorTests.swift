import AppKit
import Testing
@testable import BetterFinder

@MainActor
@Suite struct SwipeIndicatorTests {
    private func indicator() -> SwipeIndicator {
        let indicator = SwipeIndicator()
        indicator.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        return indicator
    }

    @Test func aHintOfASwipeShowsNothing() {
        let indicator = indicator()
        indicator.update(progress: 0.02, moved: 2, isArmed: false)
        #expect(indicator.ringCenter == nil)
    }

    @Test func theRingFillsAsTheFingersGo() throws {
        let indicator = indicator()
        indicator.update(progress: 0.5, moved: 50, isArmed: false)
        #expect(indicator.ringFill == 0.5)
        #expect(!indicator.isArmed)
        let halfway = try #require(indicator.ringCenter)

        indicator.update(progress: 1, moved: 96, isArmed: true)
        #expect(indicator.ringFill == 1)
        #expect(indicator.isArmed)
        // In the middle of the strip the files uncovered.
        #expect(indicator.ringCenter == CGPoint(x: 48, y: 300))
        #expect(halfway.x < 48)
    }

    @Test func forwardIsTheMirrorOfBack() throws {
        let indicator = indicator()
        indicator.update(progress: 0.7, moved: 68, isArmed: false)
        let back = try #require(indicator.ringCenter)
        indicator.update(progress: -0.7, moved: 68, isArmed: false)
        let forward = try #require(indicator.ringCenter)
        #expect(abs(forward.x - (800 - back.x)) < 0.001)
        #expect(forward.y == back.y)
        #expect(indicator.ringFill == 0.7)
    }

    @Test func comingBackDisarms() {
        let indicator = indicator()
        indicator.update(progress: 1, moved: 96, isArmed: true)
        indicator.update(progress: 0.6, moved: 58, isArmed: false)
        #expect(!indicator.isArmed)
    }
}
