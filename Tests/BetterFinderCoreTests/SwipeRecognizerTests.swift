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
}
