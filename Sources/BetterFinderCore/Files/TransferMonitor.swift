import Foundation

/// How far a copy or a move has got, and the way to stop it.
///
/// The executor writes it from its own thread while the interface reads it,
/// so every access goes through a lock.
public final class TransferMonitor: @unchecked Sendable {
    public struct Snapshot: Equatable, Sendable {
        /// Size of everything to transfer; `nil` while it is being measured.
        public var totalBytes: Int64?
        public var doneBytes: Int64
        /// Name of the file being transferred.
        public var currentName: String?
        public var isCancelled: Bool

        /// Between 0 and 1; `nil` while the total is unknown.
        public var fraction: Double? {
            guard let totalBytes else { return nil }
            guard totalBytes > 0 else { return 0 }
            return min(1, Double(doneBytes) / Double(totalBytes))
        }
    }

    private let lock = NSLock()
    private var state = Snapshot(totalBytes: nil, doneBytes: 0, currentName: nil, isCancelled: false)

    public init() {}

    public var snapshot: Snapshot {
        lock.withLock { state }
    }

    public var isCancelled: Bool {
        lock.withLock { state.isCancelled }
    }

    /// Asks the transfer to stop. What is already transferred stays.
    public func cancel() {
        lock.withLock { state.isCancelled = true }
    }

    func setTotal(_ bytes: Int64) {
        lock.withLock { state.totalBytes = bytes }
    }

    func report(doneBytes: Int64, currentName: String? = nil) {
        lock.withLock {
            state.doneBytes = doneBytes
            if let currentName { state.currentName = currentName }
        }
    }
}
