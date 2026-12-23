import CoreGraphics

/// Where a button dropped on the toolbar being composed goes.
public enum ToolbarDrop {
    /// The item before which a drop at `point` inserts, or `nil` for the end.
    ///
    /// `frames` gives the place of each item, in rows read from left to right.
    /// `spacing` is the gap between two rows.
    public static func target(
        at point: CGPoint, items: [String], frames: [String: CGRect], spacing: CGFloat
    ) -> String? {
        items.first { item in
            guard let frame = frames[item] else { return false }
            if point.y < frame.minY - spacing / 2 { return true }
            return point.y <= frame.maxY + spacing / 2 && point.x < frame.midX
        }
    }
}
