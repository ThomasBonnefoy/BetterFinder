import Foundation
import Testing
@testable import BetterFinderCore

@Suite struct HoverTimerTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    /// What the timer answers for `target` at `seconds` after the start.
    private func answer(_ timer: inout HoverTimer<Int>, _ target: Int?, _ seconds: TimeInterval) -> Bool {
        timer.update(target, at: start + seconds)
    }

    @Test func firesOnceAfterTheDelay() {
        var timer = HoverTimer<Int>(delay: 0.7)
        let r1 = answer(&timer, 1, 0)
        #expect(r1 == false)
        let r2 = answer(&timer, 1, 0.5)
        #expect(r2 == false)
        let r3 = answer(&timer, 1, 0.7)
        #expect(r3)
        let r4 = answer(&timer, 1, 1.5)
        #expect(r4 == false)
    }

    @Test func movingToAnotherTargetStartsOver() {
        var timer = HoverTimer<Int>(delay: 0.7)
        _ = answer(&timer, 1, 0)
        let r5 = answer(&timer, 2, 0.6)
        #expect(r5 == false)
        let r6 = answer(&timer, 2, 1.0)
        #expect(r6 == false)
        let r7 = answer(&timer, 2, 1.4)
        #expect(r7)
    }

    @Test func leavingEveryTargetStartsOver() {
        var timer = HoverTimer<Int>(delay: 0.7)
        _ = answer(&timer, 1, 0)
        let r8 = answer(&timer, nil, 0.6)
        #expect(r8 == false)
        let r9 = answer(&timer, 1, 0.8)
        #expect(r9 == false)
        let r10 = answer(&timer, 1, 1.6)
        #expect(r10)
    }

    @Test func aTargetCanFireAgainAfterTheDragEnded() {
        var timer = HoverTimer<Int>(delay: 0.7)
        _ = answer(&timer, 1, 0)
        let r11 = answer(&timer, 1, 1)
        #expect(r11)
        timer.reset()
        _ = answer(&timer, 1, 2)
        let r12 = answer(&timer, 1, 3)
        #expect(r12)
    }
}
