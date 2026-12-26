import Foundation

/// What changed between two listings of the same folder, so that a list can
/// slide its rows to their new places instead of drawing everything again.
///
/// Items are matched by URL. A renamed item has another URL: it is recognized
/// by what a rename leaves alone (kind of entry, size, modification date) and
/// counts as an item that moved, not as one gone and another one new.
public struct ListChanges: Equatable, Sendable {
    public struct Move: Equatable, Sendable {
        public let from: Int
        public let to: Int

        public init(from: Int, to: Int) {
            self.from = from
            self.to = to
        }
    }

    /// One operation on the rows. They apply one after the other: an index is
    /// a position in the list as the steps before left it.
    public enum Step: Equatable, Sendable {
        case remove(Int)
        case insert(Int)
        case move(from: Int, to: Int)
    }

    /// Items gone, as positions in the old list.
    public private(set) var removed: [Int] = []
    /// New items, as positions in the new list.
    public private(set) var inserted: [Int] = []
    /// The fewest items to move for the others to stay in order: from their
    /// position in the old list to the one in the new list.
    public private(set) var moved: [Move] = []
    /// Items that stay but have another name, size, date…, as positions in
    /// the new list.
    public private(set) var updated: [Int] = []

    /// How many rows appear, disappear or change place.
    public var count: Int { removed.count + inserted.count + moved.count }

    /// Position in the old list of each item of the new one, `nil` for a new
    /// item.
    private var origins: [Int?] = []
    private var oldCount = 0

    /// Fails when a listing names the same item twice: there is then no
    /// telling which one is which.
    public init?(from old: [FileItem], to new: [FileItem]) {
        var positions: [URL: Int] = [:]
        positions.reserveCapacity(old.count)
        for (index, item) in old.enumerated() where positions.updateValue(index, forKey: item.url) != nil {
            return nil
        }
        guard Set(new.map(\.url)).count == new.count else { return nil }

        oldCount = old.count
        origins = new.map { positions[$0.url] }
        let kept = Set(origins.compactMap { $0 })
        pairRenamed(
            gone: old.indices.filter { !kept.contains($0) },
            added: new.indices.filter { origins[$0] == nil },
            old: old, new: new
        )

        let stillThere = Set(origins.compactMap { $0 })
        removed = old.indices.filter { !stillThere.contains($0) }
        inserted = new.indices.filter { origins[$0] == nil }
        updated = new.indices.filter { index in
            origins[index].map { old[$0] != new[index] } ?? false
        }
        let still = Self.longestIncreasing(origins)
        moved = new.indices.compactMap { index in
            guard let origin = origins[index], !still.contains(index) else { return nil }
            return Move(from: origin, to: index)
        }
    }

    /// The same changes as operations to do in turn, the way a table wants
    /// them.
    public var steps: [Step] {
        var steps: [Step] = []
        // The list as it stands after each step, as positions in the new
        // list. Items about to go are taken out first.
        var destinations = [Int?](repeating: nil, count: oldCount)
        for (index, origin) in origins.enumerated() {
            if let origin { destinations[origin] = index }
        }
        for index in removed.reversed() {
            steps.append(.remove(index))
        }
        var current = destinations.compactMap { $0 }

        let movedTo = Set(moved.map(\.to))
        for index in origins.indices {
            let isNew = origins[index] == nil
            guard isNew || movedTo.contains(index) else { continue }
            var from: Int?
            if !isNew, let position = current.firstIndex(of: index) {
                current.remove(at: position)
                from = position
            }
            // Right after the item that comes before it, already in place.
            let target = index == 0 ? 0 : (current.firstIndex(of: index - 1) ?? -1) + 1
            current.insert(index, at: target)
            if let from {
                if from != target { steps.append(.move(from: from, to: target)) }
            } else {
                steps.append(.insert(target))
            }
        }
        return steps
    }

    // MARK: - Matching

    private struct Trace: Hashable {
        let isDirectory: Bool
        let size: Int64?
        let date: Date
    }

    /// Gives a new item the place of the one that is gone when they are, as
    /// far as one can tell, the same file. Only when there is no doubt: a
    /// single one on each side.
    private mutating func pairRenamed(gone: [Int], added: [Int], old: [FileItem], new: [FileItem]) {
        guard !gone.isEmpty, !added.isEmpty else { return }
        func byTrace(_ indices: [Int], in items: [FileItem]) -> [Trace: [Int]] {
            var groups: [Trace: [Int]] = [:]
            for index in indices {
                let item = items[index]
                guard let date = item.modificationDate else { continue }
                groups[Trace(isDirectory: item.isDirectory, size: item.size, date: date), default: []].append(index)
            }
            return groups
        }
        let goneByTrace = byTrace(gone, in: old)
        for (trace, candidates) in byTrace(added, in: new) {
            guard candidates.count == 1, let match = goneByTrace[trace], match.count == 1 else { continue }
            origins[candidates[0]] = match[0]
        }
    }

    /// Positions, in the new list, of the largest group of items already in
    /// the right order: the ones that need not move.
    private static func longestIncreasing(_ origins: [Int?]) -> Set<Int> {
        // `tails[n]` ends the best run of n + 1 items found so far.
        var tails: [Int] = []
        var previous = [Int?](repeating: nil, count: origins.count)
        for index in origins.indices {
            guard let origin = origins[index] else { continue }
            var low = 0
            var high = tails.count
            while low < high {
                let middle = (low + high) / 2
                if let tail = origins[tails[middle]], tail < origin { low = middle + 1 } else { high = middle }
            }
            if low > 0 { previous[index] = tails[low - 1] }
            if low == tails.count { tails.append(index) } else { tails[low] = index }
        }
        var result: Set<Int> = []
        var current = tails.last
        while let index = current {
            result.insert(index)
            current = previous[index]
        }
        return result
    }
}
