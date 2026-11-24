import Testing
@testable import BetterFinderCore

@Suite struct SwipeRecognizerTests {
    /// Feeds the same step until an answer comes, at most `steps` times.
    private func swipe(_ recognizer: inout SwipeRecognizer, dx: Double, dy: Double = 0, steps: Int = 40) -> SwipeDirection? {
        for _ in 0..<steps {
            if let answer = recognizer.add(dx: dx, dy: dy) { return answer }
        }
        return nil
    }

    @Test func fingersMovingRightGoBack() {
        var recognizer = SwipeRecognizer()
        recognizer.begin()
        #expect(swipe(&recognizer, dx: 10) == .back)
    }

    @Test func fingersMovingLeftGoForward() {
        var recognizer = SwipeRecognizer()
        recognizer.begin()
        #expect(swipe(&recognizer, dx: -10) == .forward)
    }

    @Test func aShortMovementDoesNothing() {
        var recognizer = SwipeRecognizer()
        recognizer.begin()
        #expect(recognizer.add(dx: 30, dy: 0) == nil)
        #expect(recognizer.add(dx: 30, dy: 0) == nil)
    }

    @Test func aSwipeAnswersOnlyOnce() {
        var recognizer = SwipeRecognizer()
        recognizer.begin()
        #expect(swipe(&recognizer, dx: 60) == .back)
        #expect(recognizer.add(dx: 60, dy: 0) == nil)
        #expect(recognizer.add(dx: 60, dy: 0) == nil)
    }

    @Test func aNewGestureCanSwipeAgain() {
        var recognizer = SwipeRecognizer()
        recognizer.begin()
        _ = swipe(&recognizer, dx: 60)
        recognizer.end()
        recognizer.begin()
        #expect(swipe(&recognizer, dx: -60) == .forward)
    }

    @Test func aVerticalScrollIsLeftAlone() {
        var recognizer = SwipeRecognizer()
        recognizer.begin()
        // Mostly down, drifting a little to the side.
        #expect(swipe(&recognizer, dx: 5, dy: 20) == nil)
        // Even if it then turns sideways, this gesture was a scroll.
        #expect(swipe(&recognizer, dx: 80, dy: 0) == nil)
    }

    @Test func aDiagonalWithTooMuchVerticalMotionDoesNotCount() {
        var recognizer = SwipeRecognizer()
        recognizer.begin()
        #expect(swipe(&recognizer, dx: 10, dy: 8) == nil)
    }

    @Test func aSwipeAfterTheFingersLeftIsIgnored() {
        var recognizer = SwipeRecognizer()
        recognizer.begin()
        recognizer.end()
        #expect(swipe(&recognizer, dx: 80) == nil)
    }

    @Test func progressFollowsTheFingersAndStopsAtOne() {
        var recognizer = SwipeRecognizer(threshold: 100)
        recognizer.begin()
        #expect(recognizer.progress == 0)
        _ = recognizer.add(dx: 25, dy: 0)
        #expect(recognizer.progress == 0.25)
        _ = recognizer.add(dx: -75, dy: 0)
        #expect(recognizer.progress == -0.5)
        _ = recognizer.add(dx: -200, dy: 0)
        #expect(recognizer.progress == -1)
    }

    @Test func aScrollHasNoProgress() {
        var recognizer = SwipeRecognizer(threshold: 100)
        recognizer.begin()
        _ = recognizer.add(dx: 10, dy: 80)
        #expect(recognizer.progress == 0)
        // Not even when it then goes sideways.
        _ = recognizer.add(dx: 200, dy: 0)
        #expect(recognizer.progress == 0)
    }

    @Test func theSwipeCountsWhenTheFingersLift() {
        var recognizer = SwipeRecognizer()
        recognizer.begin()
        _ = swipe(&recognizer, dx: 60)
        let direction = recognizer.end()
        #expect(direction == .back)
        // Once: lifting again answers nothing.
        let again = recognizer.end()
        #expect(again == nil)
    }

    @Test func aSwipeThatDidNotGoFarEnoughDoesNotCountWhenLifted() {
        var recognizer = SwipeRecognizer()
        recognizer.begin()
        _ = recognizer.add(dx: 40, dy: 0)
        let direction = recognizer.end()
        #expect(direction == nil)
    }

    @Test func aNewGestureForgetsTheArmedSwipe() {
        var recognizer = SwipeRecognizer()
        recognizer.begin()
        _ = swipe(&recognizer, dx: -60)
        recognizer.begin()
        let direction = recognizer.end()
        #expect(direction == nil)
    }
}
