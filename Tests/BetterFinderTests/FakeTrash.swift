import Foundation
@testable import BetterFinderCore

extension FileOperationExecutor {
    /// An executor that trashes into `folder`, created when first needed:
    /// the tests must leave nothing in the user's Trash.
    static func trashing(into folder: URL) -> FileOperationExecutor {
        var executor = FileOperationExecutor()
        executor.trashItem = { url in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appending(path: "\(UUID().uuidString)-\(url.lastPathComponent)")
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        return executor
    }
}
