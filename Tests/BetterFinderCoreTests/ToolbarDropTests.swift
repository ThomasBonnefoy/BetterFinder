import CoreGraphics
import Testing
@testable import BetterFinderCore

@Suite struct ToolbarDropTests {
    /// Two rows: a and b, then c.
    private let frames: [String: CGRect] = [
        "a": CGRect(x: 0, y: 0, width: 40, height: 30),
        "b": CGRect(x: 48, y: 0, width: 40, height: 30),
        "c": CGRect(x: 0, y: 38, width: 40, height: 30),
    ]

    private func target(_ x: CGFloat, _ y: CGFloat) -> String? {
        ToolbarDrop.target(at: CGPoint(x: x, y: y), items: ["a", "b", "c"], frames: frames, spacing: 8)
    }

    @Test func theLeftHalfOfAButtonInsertsBeforeIt() {
        #expect(target(10, 15) == "a")
        #expect(target(50, 15) == "b")
    }

    @Test func theRightHalfInsertsBeforeTheNextOne() {
        #expect(target(30, 15) == "b")
    }

    @Test func theEndOfARowInsertsBeforeTheNextRow() {
        #expect(target(200, 15) == "c")
    }

    @Test func afterTheLastButtonIsTheEnd() {
        #expect(target(200, 50) == nil)
        #expect(target(10, 200) == nil)
    }
}
