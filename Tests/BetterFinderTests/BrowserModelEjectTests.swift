import BetterFinderCore
import Foundation
import Testing
@testable import BetterFinder

@MainActor
@Suite struct BrowserModelEjectTests {
    private func volume(_ path: String, isLocal: Bool = true, isEjectable: Bool = false, isInternal: Bool = false) -> VolumeInfo {
        VolumeInfo(url: URL(filePath: path), name: "Clé", isLocal: isLocal, isEjectable: isEjectable, isInternal: isInternal)
    }

    @Test func everythingButTheInternalDisksCanBeEjected() {
        #expect(!volume("/", isInternal: true).canEject)
        #expect(!volume("/Volumes/Données", isInternal: true).canEject)
        #expect(volume("/Volumes/Cle", isEjectable: true).canEject)
        #expect(volume("/Volumes/SSD").canEject)
        #expect(volume("/Volumes/partage", isLocal: false).canEject)
    }

    @Test func aWindowOnAnUnmountedDiskGoesBackToTheComputer() {
        let model = BrowserModel(start: URL(filePath: "/Volumes/Cle/photos"))
        model.volumeWasUnmounted(URL(filePath: "/Volumes/Cl"))
        #expect(!model.isOnComputer)
        model.volumeWasUnmounted(URL(filePath: "/Volumes/Cle"))
        #expect(model.isOnComputer)
    }

    @Test func aDiskThatCannotBeEjectedSaysWhy() async {
        let model = BrowserModel(start: URL(filePath: "/Volumes/Cle"))
        model.ejector = { _ in throw CocoaError(.fileWriteVolumeReadOnly) }
        model.eject(volume("/Volumes/Cle", isEjectable: true))
        while model.activity != nil { await Task.yield() }
        #expect(model.alert?.title == "Impossible d'éjecter « Clé »")
        #expect(!model.isOnComputer)
    }
}
