import Foundation
import Testing
@testable import BetterFinderCore

@Suite struct NetworkDriveTests {
    @Test func addressFormsAllGiveAnSMBURL() {
        #expect(NetworkDrive.url(fromAddress: "smb://nas/share") == URL(string: "smb://nas/share"))
        #expect(NetworkDrive.url(fromAddress: #"\\nas\share"#) == URL(string: "smb://nas/share"))
        #expect(NetworkDrive.url(fromAddress: "  nas/share  ") == URL(string: "smb://nas/share"))
        #expect(NetworkDrive.url(fromAddress: "nas.example.org/Data/Team") == URL(string: "smb://nas.example.org/Data/Team"))
    }

    @Test func aPasswordTypedInTheAddressIsDropped() {
        let url = NetworkDrive.url(fromAddress: "smb://someone:s3cret@nas/share")
        #expect(url == URL(string: "smb://someone@nas/share"))
        #expect(url?.absoluteString.contains("s3cret") == false)

        let drive = NetworkDrive(name: "A", url: URL(string: "smb://someone:s3cret@nas/share")!)
        #expect(drive.url.absoluteString == "smb://someone@nas/share")
        // The account stays: it is the one to connect with.
        #expect(drive.username == "someone")
        #expect(NetworkDrive(name: "A", url: URL(string: "smb://nas/share")!).username == nil)
    }

    @Test func otherProtocolsAreKept() {
        #expect(NetworkDrive.url(fromAddress: "afp://server/Volume") == URL(string: "afp://server/Volume"))
        #expect(NetworkDrive.url(fromAddress: "nfs://server/export/data") == URL(string: "nfs://server/export/data"))
    }

    @Test func addressWithoutAShareIsRejected() {
        #expect(NetworkDrive.url(fromAddress: "") == nil)
        #expect(NetworkDrive.url(fromAddress: "smb://nas") == nil)
        #expect(NetworkDrive.url(fromAddress: "smb://nas/") == nil)
        #expect(NetworkDrive.url(fromAddress: "nas") == nil)
        #expect(NetworkDrive.url(fromAddress: "/Users/someone") == nil)
        #expect(NetworkDrive.url(fromAddress: "~/Documents") == nil)
    }

    @Test func hostPortAndSharePath() {
        let drive = NetworkDrive(name: "Team", url: URL(string: "smb://NAS.Example.org/Data/Team%20A/")!)
        #expect(drive.host == "nas.example.org")
        #expect(drive.port == 445)
        #expect(drive.sharePath == "Data/Team A")

        #expect(NetworkDrive(name: "x", url: URL(string: "afp://s/v")!).port == 548)
        #expect(NetworkDrive(name: "x", url: URL(string: "nfs://s/v")!).port == 2049)
        #expect(NetworkDrive(name: "x", url: URL(string: "smb://s:4455/v")!).port == 4455)
    }

    @Test func recognizesItsOwnAddress() {
        let drive = NetworkDrive(name: "Commun", url: URL(string: "smb://nas/Commun")!)
        #expect(drive.pointsTo(URL(string: "smb://NAS/commun/")!))
        #expect(!drive.pointsTo(URL(string: "smb://nas/commun/sub")!))
        #expect(!drive.pointsTo(URL(string: "smb://other/commun")!))
        #expect(!drive.pointsTo(URL(string: "afp://nas/commun")!))
    }

    @Test func suggestedNameIsTheLastFolder() {
        #expect(NetworkDrive.suggestedName(for: URL(string: "smb://nas/share")!) == "share")
        #expect(NetworkDrive.suggestedName(for: URL(string: "smb://nas/Data/Team%20A")!) == "Team A")
    }
}

@Suite struct NetworkDriveStoreTests {
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "BetterFinderStoreTests-\(UUID().uuidString)/nested/drives.json")
    }

    @Test func missingFileMeansNoDrive() throws {
        #expect(try NetworkDriveStore(fileURL: temporaryFile()).load().isEmpty)
    }

    @Test func savedDrivesAreReadBack() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent().deletingLastPathComponent()) }
        let store = NetworkDriveStore(fileURL: file)
        let drives = [
            NetworkDrive(name: "Commun", url: URL(string: "smb://nas/commun")!, username: "someone", reconnectAutomatically: true),
            NetworkDrive(name: "Perso", url: URL(string: "smb://nas/home/someone")!),
        ]

        try store.save(drives)
        #expect(try store.load() == drives)
    }

    @Test func noPasswordFieldIsEverWritten() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent().deletingLastPathComponent()) }
        let store = NetworkDriveStore(fileURL: file)
        try store.save([NetworkDrive(name: "A", url: URL(string: "smb://nas/a")!, username: "someone")])

        let text = try String(contentsOf: file, encoding: .utf8).lowercased()
        #expect(!text.contains("password"))
        #expect(text.contains("smb://nas/a"))
    }

    @Test func aPasswordInAnOlderFileIsRemovedFromTheFile() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent().deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let old = """
        {"version":1,"drives":[{"id":"7C1A5E52-0F4B-4D2C-9B8E-2D6A3F1E9A10","name":"A",\
        "url":"smb://someone:s3cret@nas/a","reconnectAutomatically":false}]}
        """
        try Data(old.utf8).write(to: file)

        let drives = try NetworkDriveStore(fileURL: file).load()
        #expect(drives.first?.url.absoluteString == "smb://someone@nas/a")
        #expect(drives.first?.username == "someone")
        #expect(!(try String(contentsOf: file, encoding: .utf8)).contains("s3cret"))
    }

    @Test func theFileIsOnlyReadableByItsOwner() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent().deletingLastPathComponent()) }
        try NetworkDriveStore(fileURL: file).save([NetworkDrive(name: "A", url: URL(string: "smb://nas/a")!)])
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func corruptedFileThrows() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent().deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        #expect(throws: (any Error).self) {
            _ = try NetworkDriveStore(fileURL: file).load()
        }
    }
}
