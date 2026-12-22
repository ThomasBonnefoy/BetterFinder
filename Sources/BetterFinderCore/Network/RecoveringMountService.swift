import Foundation

/// Gets drives to connect when the macOS authentication agent
/// (`NetAuthSysAgent`) is hung: every mount request then waits for ever,
/// although the server answers. Restarting the agent, which launchd does on
/// demand, unblocks them.
///
/// Every connection is first tried without any window: with a password in the
/// Keychain it succeeds, and a lack of answer can only mean the agent is
/// stuck. The login window is only asked for afterwards.
public struct RecoveringMountService: DriveMounting {
    private let base: any DriveMounting
    private let recovery: AgentRecovery

    public init(
        base: any DriveMounting = NetFSMountService(silentTimeout: 15),
        restartAgent: @escaping @Sendable () -> Void = { RecoveringMountService.restartNetAuthAgent() }
    ) {
        self.base = base
        self.recovery = AgentRecovery(restart: restartAgent)
    }

    public func mount(_ drive: NetworkDrive, allowUI: Bool) async throws -> URL {
        do {
            return try await mountSilently(drive)
        } catch let error as MountError where allowUI && Self.windowMayHelp(error) {
            await recovery.loginWindowOpened()
            do {
                let mountPoint = try await base.mount(drive, allowUI: true)
                await recovery.loginWindowClosed()
                return mountPoint
            } catch {
                await recovery.loginWindowClosed()
                throw error
            }
        }
    }

    public func unmount(_ mountPoint: URL, force: Bool) async throws {
        try await base.unmount(mountPoint, force: force)
    }

    private func mountSilently(_ drive: NetworkDrive) async throws -> URL {
        let restarts = await recovery.restarts
        do {
            return try await base.mount(drive, allowUI: false)
        } catch let error as MountError {
            guard await recovery.shouldRetry(after: error, restartsBefore: restarts) else { throw error }
            return try await base.mount(drive, allowUI: false)
        }
    }

    private static func windowMayHelp(_ error: MountError) -> Bool {
        switch error {
        case .serverUnreachable, .timedOut, .cancelled: false
        default: true
        }
    }

    /// Only reaches the current user's agent.
    public static func restartNetAuthAgent() {
        let killall = Process()
        killall.executableURL = URL(filePath: "/usr/bin/killall")
        killall.arguments = ["NetAuthSysAgent"]
        killall.standardError = FileHandle.nullDevice
        do {
            try killall.run()
            killall.waitUntilExit()
        } catch {
            // Nothing to do: the retry then fails like the first attempt.
        }
    }
}

/// Restarts the agent once for all the mounts it blocked.
private actor AgentRecovery {
    private(set) var restarts = 0
    private var loginWindows = 0
    private let restart: @Sendable () -> Void

    init(restart: @escaping @Sendable () -> Void) {
        self.restart = restart
    }

    func loginWindowOpened() { loginWindows += 1 }
    func loginWindowClosed() { loginWindows -= 1 }

    func shouldRetry(after error: MountError, restartsBefore: Int) -> Bool {
        // Another mount restarted the agent meanwhile, which also drops the
        // requests that were in progress.
        if restarts != restartsBefore { return true }
        // Restarting would close a login window the user is filling in.
        guard error == .timedOut, loginWindows == 0 else { return false }
        restarts += 1
        restart()
        return true
    }
}
