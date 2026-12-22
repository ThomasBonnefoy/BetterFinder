import Foundation
import Testing
@testable import BetterFinderCore

/// Answers each mount with the next scripted result, then succeeds.
private final class ScriptedMounter: DriveMounting, @unchecked Sendable {
    private let lock = NSLock()
    private var failures: [MountError]
    private var calls: [Bool] = []
    private var restartCount = 0

    init(failures: [MountError]) {
        self.failures = failures
    }

    /// The `allowUI` of each mount call.
    var allowUICalls: [Bool] { lock.withLock { calls } }
    var restarts: Int { lock.withLock { restartCount } }
    func restart() { lock.withLock { restartCount += 1 } }

    func mount(_ drive: NetworkDrive, allowUI: Bool) async throws -> URL {
        let failure: MountError? = lock.withLock {
            calls.append(allowUI)
            return failures.isEmpty ? nil : failures.removeFirst()
        }
        if let failure { throw failure }
        return URL(filePath: "/Volumes/share", directoryHint: .isDirectory)
    }

    func unmount(_ mountPoint: URL, force: Bool) async throws {}
}

@Suite struct RecoveringMountServiceTests {
    private let drive = NetworkDrive(name: "Data", url: URL(string: "smb://server/share")!)

    private func service(_ mounter: ScriptedMounter) -> RecoveringMountService {
        RecoveringMountService(base: mounter, restartAgent: { mounter.restart() })
    }

    @Test func aWorkingMountNeitherRestartsNorShowsAWindow() async throws {
        let mounter = ScriptedMounter(failures: [])
        _ = try await service(mounter).mount(drive, allowUI: true)
        #expect(mounter.allowUICalls == [false])
        #expect(mounter.restarts == 0)
    }

    @Test func aHungAgentIsRestartedAndTheMountRetried() async throws {
        let mounter = ScriptedMounter(failures: [.timedOut])
        _ = try await service(mounter).mount(drive, allowUI: false)
        #expect(mounter.allowUICalls == [false, false])
        #expect(mounter.restarts == 1)
    }

    @Test func aMountStillHungAfterTheRestartFails() async {
        let mounter = ScriptedMounter(failures: [.timedOut, .timedOut])
        await #expect(throws: MountError.timedOut) {
            _ = try await service(mounter).mount(drive, allowUI: true)
        }
        #expect(mounter.allowUICalls == [false, false])
        #expect(mounter.restarts == 1)
    }

    @Test func aMissingPasswordOpensTheLoginWindow() async throws {
        let mounter = ScriptedMounter(failures: [.authenticationFailed])
        _ = try await service(mounter).mount(drive, allowUI: true)
        #expect(mounter.allowUICalls == [false, true])
        #expect(mounter.restarts == 0)
    }

    @Test func aSilentMountNeverOpensAWindow() async {
        let mounter = ScriptedMounter(failures: [.authenticationFailed])
        await #expect(throws: MountError.authenticationFailed) {
            _ = try await service(mounter).mount(drive, allowUI: false)
        }
        #expect(mounter.allowUICalls == [false])
    }

    @Test func anUnreachableServerFailsAtOnce() async {
        let mounter = ScriptedMounter(failures: [.serverUnreachable])
        await #expect(throws: MountError.serverUnreachable) {
            _ = try await service(mounter).mount(drive, allowUI: true)
        }
        #expect(mounter.allowUICalls == [false])
        #expect(mounter.restarts == 0)
    }
}
