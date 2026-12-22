/// A part of the sidebar that the user can move: a section, or the row of
/// the computer's overview.
public enum SidebarSection: String, CaseIterable, Sendable {
    case computer, favorites, drives, places
}

/// The order of the sidebar's sections, saved as "drives,favorites,places".
public struct SidebarSectionOrder: Equatable, Sendable {
    public private(set) var sections: [SidebarSection]

    /// Reads a saved order. Unknown and repeated names are ignored, and the
    /// sections it does not name follow in their standard order. The computer
    /// stays on top when it is not named: an order saved before it could move
    /// did not mention it.
    public init(_ saved: String = "") {
        var sections: [SidebarSection] = []
        let named = saved.split(separator: ",").compactMap { SidebarSection(rawValue: String($0)) }
        for section in named + SidebarSection.allCases where !sections.contains(section) {
            sections.append(section)
        }
        if !named.contains(.computer), let index = sections.firstIndex(of: .computer) {
            sections.insert(sections.remove(at: index), at: 0)
        }
        self.sections = sections
    }

    public var saved: String { sections.map(\.rawValue).joined(separator: ",") }

    public func canMove(_ section: SidebarSection, by offset: Int) -> Bool {
        guard let index = sections.firstIndex(of: section) else { return false }
        return sections.indices.contains(index + offset)
    }

    public mutating func move(_ section: SidebarSection, by offset: Int) {
        guard canMove(section, by: offset), let index = sections.firstIndex(of: section) else { return }
        sections.swapAt(index, index + offset)
    }

    /// Puts a section where another one is: before it when it comes from
    /// below, after it when it comes from above.
    public mutating func move(_ section: SidebarSection, onto target: SidebarSection) {
        guard section != target,
              let source = sections.firstIndex(of: section),
              let destination = sections.firstIndex(of: target)
        else { return }
        sections.remove(at: source)
        sections.insert(section, at: destination)
    }
}
