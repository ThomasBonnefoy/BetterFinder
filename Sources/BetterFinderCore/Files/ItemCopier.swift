import Darwin
import Foundation

/// Copies one item (a file, a link or a whole folder) while reporting how
/// far it is, which `FileManager.copyItem` cannot do. It goes through
/// `copyfile`, the system routine `FileManager` itself relies on.
struct ItemCopier {
    let monitor: TransferMonitor

    struct Cancelled: Error {}

    private final class Progress {
        let monitor: TransferMonitor
        /// Bytes transferred before this item, and the most it can add.
        let base: Int64
        let size: Int64
        /// Bytes of the files of this item already finished.
        var finished: Int64 = 0
        var current: Int64 = 0
        var currentPath = ""
        var errorNumber: Int32 = 0

        init(monitor: TransferMonitor, base: Int64, size: Int64) {
            self.monitor = monitor
            self.base = base
            self.size = size
        }

        func report(path: String, copied: Int64) {
            if path != currentPath {
                finished += current
                currentPath = path
            }
            current = copied
            monitor.report(
                doneBytes: base + min(size, finished + current),
                currentName: (path as NSString).lastPathComponent
            )
        }
    }

    /// Copies `source` to `destination`, which must not exist. On failure or
    /// cancellation, what was partly written at `destination` is removed.
    ///
    /// `base` is what was transferred before this item and `size` its size.
    func copy(_ source: URL, to destination: URL, base: Int64, size: Int64) throws {
        if monitor.isCancelled { throw Cancelled() }
        monitor.report(doneBytes: base, currentName: source.lastPathComponent)
        // Checked here so that the clean-up below can never remove something
        // that was already there.
        var info = stat()
        guard lstat(destination.path, &info) != 0 else { throw POSIXError(.EEXIST) }

        let progress = Progress(monitor: monitor, base: base, size: size)
        let callback: copyfile_callback_t = { what, stage, state, sourcePath, _, context in
            guard let context else { return COPYFILE_CONTINUE }
            let progress = Unmanaged<Progress>.fromOpaque(context).takeUnretainedValue()
            // Without this, a recursive copy skips what fails and carries on.
            if stage == COPYFILE_ERR {
                progress.errorNumber = errno
                return COPYFILE_QUIT
            }
            if progress.monitor.isCancelled { return COPYFILE_QUIT }
            if what == COPYFILE_COPY_DATA, stage == COPYFILE_PROGRESS, let sourcePath {
                var copied: off_t = 0
                copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
                progress.report(path: String(cString: sourcePath), copied: copied)
            }
            return COPYFILE_CONTINUE
        }

        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(callback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(progress).toOpaque())

        // Clone where the volume allows it (instant on APFS), copy otherwise.
        let flags = copyfile_flags_t(
            COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_CLONE | COPYFILE_EXCL | COPYFILE_NOFOLLOW
        )
        let result = withExtendedLifetime(progress) {
            source.withUnsafeFileSystemRepresentation { from in
                destination.withUnsafeFileSystemRepresentation { to in
                    copyfile(from, to, state, flags)
                }
            }
        }
        let errorNumber = progress.errorNumber != 0 ? progress.errorNumber : errno

        if monitor.isCancelled {
            try? FileManager.default.removeItem(at: destination)
            throw Cancelled()
        }
        if result != 0 || progress.errorNumber != 0 {
            try? FileManager.default.removeItem(at: destination)
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(errorNumber),
                userInfo: [NSLocalizedDescriptionKey:
                    "Impossible de copier « \(source.lastPathComponent) » : \(String(cString: strerror(errorNumber)))."]
            )
        }
        monitor.report(doneBytes: base + size)
    }

    /// The bytes held by the files of an item. Stops early once cancelled.
    func size(of item: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let values = try? item.resourceValues(forKeys: keys) else { return 0 }
        if values.isRegularFile == true { return Int64(values.fileSize ?? 0) }
        guard values.isDirectory == true, values.isSymbolicLink != true,
              let walker = FileManager.default.enumerator(at: item, includingPropertiesForKeys: Array(keys))
        else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walker {
            if monitor.isCancelled { break }
            if let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true {
                total += Int64(values.fileSize ?? 0)
            }
        }
        return total
    }
}
