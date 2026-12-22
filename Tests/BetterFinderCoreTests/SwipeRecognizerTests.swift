import Testing
@testable import BetterFinderCore

@Suite struct SwipeRecognizerTests {
    /// A gesture that moves `dx`, `dy` at each of `steps` events.
    private func gesture(dx: Double, dy: Double = 0, steps: Int = 10) -> SwipeRecognizer {
        var recognizer = SwipeRecognizer(threshold: 100)
        recognizer.begin()
        for _ in 0..<steps { recognizer.add(dx: dx, dy: dy) }
        return recognizer
    }

    @Test func fingersMovingRightGoBackWhenTheyLift() {
        var recognizer = gesture(dx: 15)
        #expect(recognizer.armed == .back)
        let direction = recognizer.end()
        #expect(direction == .back)
    }

    @Test func fingersMovingLeftGoForward() {
        var recognizer = gesture(dx: -15)
        let direction = recognizer.end()
        #expect(direction == .forward)
    }

    @Test func aShortSwipeDoesNothing() {
        var recognizer = gesture(dx: 5)
        #expect(recognizer.armed == nil)
        let direction = recognizer.end()
        #expect(direction == nil)
    }

    @Test func comingBackBeforeLiftingCancels() {
        var recognizer = gesture(dx: 15)
        for _ in 0..<8 { recognizer.add(dx: -15, dy: 0) }
        let direction = recognizer.end()
        #expect(direction == nil)
    }

    @Test func thePageFollowsTheFingers() {
        let recognizer = gesture(dx: 15, steps: 4)
        #expect(recognizer.distance == 60)
        #expect(recognizer.progress == 0.6)
    }

    @Test func progressStopsAtOne() {
        let recognizer = gesture(dx: -50, steps: 10)
        #expect(recognizer.distance == -500)
        #expect(recognizer.progress == -1)
    }

    @Test func aVerticalScrollIsLeftAlone() {
        var recognizer = gesture(dx: 5, dy: 20)
        #expect(recognizer.distance == 0)
        // Even if it then turns sideways, this gesture was a scroll.
        for _ in 0..<10 { recognizer.add(dx: 80, dy: 0) }
        #expect(recognizer.distance == 0)
        let direction = recognizer.end()
        #expect(direction == nil)
    }

    @Test func aDiagonalThatGoesTooMuchDownDoesNotCount() {
        var recognizer = SwipeRecognizer(threshold: 100)
        recognizer.begin()
        recognizer.add(dx: 120, dy: 70)
        #expect(recognizer.armed == nil)
    }

    @Test func nothingCountsOutsideAGesture() {
        var recognizer = SwipeRecognizer(threshold: 100)
        recognizer.add(dx: 500, dy: 0)
        #expect(recognizer.distance == 0)
        let direction = recognizer.end()
        #expect(direction == nil)
    }

    @Test func liftingTwiceAnswersOnce() {
        var recognizer = gesture(dx: 15)
        _ = recognizer.end()
        let again = recognizer.end()
        #expect(again == nil)
    }

    @Test func aNewGestureStartsFromZero() {
        var recognizer = gesture(dx: 15)
        recognizer.begin()
        #expect(recognizer.distance == 0)
        #expect(recognizer.armed == nil)
    }
}
