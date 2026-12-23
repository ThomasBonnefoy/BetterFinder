import Foundation
import Testing
import UniformTypeIdentifiers
@testable import BetterFinderCore

struct ServiceEntryTests {
    private func info(_ service: [String: Any], named name: String = "Do it") -> [String: Any] {
        var service = service
        service["NSMenuItem"] = ["default": name]
        return ["NSServices": [service]]
    }

    @Test func aServiceForApplicationsOnlyTakesApplications() throws {
        let entry = try #require(ServiceEntry.entries(
            fromInfo: info(["NSSendFileTypes": ["com.apple.application-bundle"]]), provider: "Cleaner").first)
        #expect(entry.accepts([.applicationBundle]))
        #expect(!entry.accepts([.applicationBundle, .plainText]))
        #expect(!entry.accepts([]))
    }

    @Test func aServiceTakingFileNamesTakesAnyFile() throws {
        let entry = try #require(ServiceEntry.entries(
            fromInfo: info(["NSSendTypes": ["NSFilenamesPboardType"]]), provider: "A").first)
        #expect(entry.accepts([.folder, .png]))
    }

    @Test func textOnlyAndOtherApplicationsServicesAreLeftOut() {
        #expect(ServiceEntry.entries(fromInfo: info(["NSSendTypes": ["public.plain-text"]]), provider: "A").isEmpty)
        let finderOnly: [String: Any] = [
            "NSSendFileTypes": ["public.item"],
            "NSRequiredContext": ["NSApplicationIdentifier": "com.apple.finder"],
        ]
        #expect(ServiceEntry.entries(fromInfo: info(finderOnly), provider: "A").isEmpty)
    }

    @Test func theTitleIsTranslatedAndLosesItsSubmenu() throws {
        let entry = try #require(ServiceEntry.entries(
            fromInfo: info(["NSSendFileTypes": ["public.item"]], named: "Tool/Unpack"),
            provider: "Tool", localize: { _ in "Outil/Décompresser" }).first)
        #expect(entry.title == "Décompresser")
        #expect(entry.menuName == "Tool/Unpack")
    }
}
