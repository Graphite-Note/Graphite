/**
 * File: SiriTrialNotesTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The notes the Siri device test sends: which files are notes, how they are named, and what is left out.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class SiriTrialNotesTests: XCTestCase {
    /// The device's vault list, holding `folders` opened one after the other, the last one last.
    private func defaultsHolding(_ folders: [(name: String, root: URL)]) throws -> UserDefaults {
        let suiteName = "SiriTrialNotesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        var list = VaultList()
        for (position, folder) in folders.enumerated() {
            list.recordOpening(name: folder.name, location: try VaultLocator.location(forPickedFolder: folder.root), path: folder.root.path,
                               at: Date(timeIntervalSince1970: 1_796_000_000 + Double(position)))
        }
        defaults.set(try JSONEncoder().encode(list), forKey: "GraphiteKnownVaults")
        return defaults
    }

    private func identifiersOfNotesInTheVaultOpenedLast(defaults: UserDefaults) async throws -> [String] {
        try await SiriTrialNotes.identifiersOfNotes(inVault: try SiriTrialNotes.vaultOpenedLast(defaults: defaults), defaults: defaults)
    }

    func testEveryMarkdownNoteIsSentWithItsTextWhateverItsFolderOrName() async throws {
        let vault = try TemporaryVault.make(prefix: "SiriVault", files: [
            "2026-11-03.md": "", "Meals/Lasagne.md": "Bake for 73 minutes.", "Meals/Sub/C# notes.markdown": "No heading here.",
            "Meals/photo.png": "not a note", ".obsidian/app.json": "{}", ".trash/Old.md": "deleted",
        ], for: self)
        let defaults = try defaultsHolding([("Home", vault.root)])

        let notes = await SiriTrialNotes.notes(identifiedBy: try await identifiersOfNotesInTheVaultOpenedLast(defaults: defaults),
                                               defaults: defaults)

        XCTAssertEqual(notes.map(\.name), ["2026-11-03", "Lasagne", "C# notes"])
        XCTAssertEqual(notes.map(\.folderPath), ["", "Meals", "Meals/Sub"])
        XCTAssertEqual(notes.map(\.text), ["", "Bake for 73 minutes.", "No heading here."])
        XCTAssertEqual(Set(notes.map(\.vaultName)), ["Home"])
    }

    func testNotesOfOneNameInTwoVaultsStayApart() async throws {
        let work = try TemporaryVault.make(prefix: "SiriWork", files: ["Shopping list.md": "toner"], for: self)
        let home = try TemporaryVault.make(prefix: "SiriHome", files: ["Shopping list.md": "eggs"], for: self)
        let workIdentifiers = try await identifiersOfNotesInTheVaultOpenedLast(defaults: try defaultsHolding([("Work", work.root)]))
        let defaults = try defaultsHolding([("Work", work.root), ("Home", home.root)])
        let identifiers = try await identifiersOfNotesInTheVaultOpenedLast(defaults: defaults)

        let notes = await SiriTrialNotes.notes(identifiedBy: identifiers, defaults: defaults)

        XCTAssertEqual(notes.map(\.text), ["eggs"], "Only the vault opened last is sent.")
        XCTAssertNotEqual(identifiers, workIdentifiers)
    }

    func testANoteThatIsGoneOrAnIdentifierOfAnotherKindIsLeftOut() async throws {
        let vault = try TemporaryVault.make(prefix: "SiriVault", files: ["Kept.md": "here", "Gone.md": "soon gone"], for: self)
        let defaults = try defaultsHolding([("Home", vault.root)])
        let identifiers = try await identifiersOfNotesInTheVaultOpenedLast(defaults: defaults)
        let vaultIdentifier = try XCTUnwrap(identifiers.first?.split(separator: "/").first.map(String.init))
        try FileManager.default.removeItem(at: vault.root.appendingPathComponent("Gone.md"))

        let notes = await SiriTrialNotes.notes(
            identifiedBy: identifiers + ["nonsense", vaultIdentifier + "/../outside.md", vaultIdentifier + "/.trash/Old.md", UUID().uuidString + "/Kept.md"],
            defaults: defaults)

        XCTAssertEqual(notes.map(\.name), ["Kept"])
    }

    func testTheLinkNamesTheVaultByItsIdentifier() throws {
        let vaultIdentifier = UUID()
        let link = try XCTUnwrap(SiriTrialNotes.openingLink(toNoteIdentifiedBy: vaultIdentifier.uuidString + "/Meals/Lasagne.md"))
        let parsed = try XCTUnwrap(VaultURI(url: link))
        XCTAssertEqual(parsed.vault, vaultIdentifier.uuidString)
        XCTAssertEqual(parsed.action, .open(file: "Meals/Lasagne", path: nil))
        XCTAssertNil(SiriTrialNotes.openingLink(toNoteIdentifiedBy: "nonsense"))
    }

    func testARebuildSendsTheVaultThatWasSentNotTheOneOpenedSince() async throws {
        let sent = try TemporaryVault.make(prefix: "SiriSent", files: ["Lasagne.md": "73 minutes"], for: self)
        let personal = try TemporaryVault.make(prefix: "SiriPersonal", files: ["Diary.md": "private"], for: self)
        let defaults = try defaultsHolding([("Sent", sent.root), ("Personal", personal.root)])
        let vaults = VaultLibrary(defaults: defaults).vaults
        SiriTrialNotes.recordSending(ofVault: try XCTUnwrap(vaults.first { vault in vault.name == "Sent" }).id, defaults: defaults)

        let vaultIdentifier = try XCTUnwrap(SiriTrialNotes.sentVault(defaults: defaults))
        let notes = await SiriTrialNotes.notes(identifiedBy: try await SiriTrialNotes.identifiersOfNotes(inVault: vaultIdentifier, defaults: defaults),
                                               defaults: defaults)

        XCTAssertNotEqual(vaultIdentifier, try SiriTrialNotes.vaultOpenedLast(defaults: defaults))
        XCTAssertEqual(notes.map(\.name), ["Lasagne"])
        SiriTrialNotes.recordSending(ofVault: nil, defaults: defaults)
        XCTAssertNil(SiriTrialNotes.sentVault(defaults: defaults))
    }

    func testWithoutAVaultItSaysSoAndNothingCountsAsSent() async throws {
        let defaults = try defaultsHolding([])
        XCTAssertThrowsError(try SiriTrialNotes.vaultOpenedLast(defaults: defaults)) { error in
            XCTAssertEqual(error as? SiriTrialNotes.Failure, .noVault)
        }
        XCTAssertNil(SiriTrialNotes.sentVault(defaults: defaults))
    }
}
