/// The questions still to ask about a copy or a move, and the answers so far.
public struct ConflictQueue: Equatable, Sendable {
    public private(set) var pending: [TransferConflict]
    public private(set) var resolutions = ConflictResolutions()
    /// Answers given "for all", by kind: one given for files never applies
    /// to a whole folder.
    private var forAll: [TransferConflict.Kind: ConflictResolution] = [:]

    public init(_ conflicts: [TransferConflict]) {
        pending = conflicts
    }

    public var current: TransferConflict? { pending.first }

    /// Answers the current question. Returns the folders to merge, whose
    /// content is still to be looked at.
    public mutating func answer(_ resolution: ConflictResolution, applyToAll: Bool) -> [TransferConflict] {
        guard let current, current.allowed.contains(resolution) else { return [] }
        if applyToAll { forAll[current.kind] = resolution }
        pending.removeFirst()
        resolutions[current.source.url] = resolution
        var merged = resolution == .merge ? [current] : []
        if applyToAll { merged += settle() }
        return merged
    }

    /// Adds the conflicts found inside merged folders, to be asked first.
    public mutating func insert(_ nested: [TransferConflict]) {
        pending.insert(contentsOf: nested, at: 0)
        _ = settle()
    }

    /// Takes out the questions an earlier "for all" answers.
    private mutating func settle() -> [TransferConflict] {
        var merged: [TransferConflict] = []
        pending.removeAll { conflict in
            guard let resolution = forAll[conflict.kind], conflict.allowed.contains(resolution) else { return false }
            resolutions[conflict.source.url] = resolution
            if resolution == .merge { merged.append(conflict) }
            return true
        }
        return merged
    }
}
