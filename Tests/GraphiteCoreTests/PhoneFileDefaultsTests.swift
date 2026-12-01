/**
 * File: PhoneFileDefaultsTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The phone's file defaults: links updated on rename when the vault's app.json does not say, and restoring from the trash.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

/// "Automatically update internal links" is on by default on the phone without writing it into the vault, and a deletion
/// can be taken back from the trash.
final class PhoneFileDefaultsTests: XCTestCase {
    private func data(_ json: String) -> Data { Data(json.utf8) }

    func testALinkSettingTheFileDoesNotHaveIsOnWhereThePhoneAsksForIt() throws {
        let settings = try ObsidianSettings(applicationConfigurationData: data("{}"), updatesLinksWhenKeyIsAbsent: true)
        XCTAssertTrue(settings.updatesLinksAutomatically)
        XCTAssertFalse(try ObsidianSettings(applicationConfigurationData: data("{}")).updatesLinksAutomatically, "Obsidian's own default stays off.")
    }

    func testAChoiceTheFileHoldsIsKeptOnThePhone() throws {
        let off = try ObsidianSettings(applicationConfigurationData: data("{\"alwaysUpdateLinks\": false}"), updatesLinksWhenKeyIsAbsent: true)
        XCTAssertFalse(off.updatesLinksAutomatically)
        let on = try ObsidianSettings(applicationConfigurationData: data("{\"alwaysUpdateLinks\": true}"))
        XCTAssertTrue(on.updatesLinksAutomatically)
    }

    func testSavingAnotherSettingDoesNotWriteTheLinkDefault() throws {
        let existing = data("{\"trashOption\": \"local\"}")
        let phoneSettings = try ObsidianSettings(applicationConfigurationData: existing, updatesLinksWhenKeyIsAbsent: true)
        var changed = phoneSettings
        changed.fileSortOrder = .byModifiedTime
        let merged = try changed.mergedApplicationConfigurationData(existingData: existing, changedFrom: phoneSettings)
        let text = String(decoding: merged, as: UTF8.self)
        XCTAssertFalse(text.contains("alwaysUpdateLinks"), text)
        XCTAssertTrue(text.contains("fileSortOrder"), text)
    }

    func testChangingTheLinkSettingWritesIt() throws {
        let existing = data("{}")
        let phoneSettings = try ObsidianSettings(applicationConfigurationData: existing, updatesLinksWhenKeyIsAbsent: true)
        var changed = phoneSettings
        changed.updatesLinksAutomatically = false
        let text = String(decoding: try changed.mergedApplicationConfigurationData(existingData: existing, changedFrom: phoneSettings), as: UTF8.self)
        XCTAssertTrue(text.contains("\"alwaysUpdateLinks\": false"), text)
    }

    func testADeletedNoteComesBackFromTheVaultTrash() async throws {
        let temporaryVault = try TemporaryVault.make(prefix: "Restore", files: ["Notes/Idea.md": "kept"], for: self)
        let vault = temporaryVault.root
        let store = VaultStore(root: vault)
        let path = try VaultPath("Notes/Idea.md")
        let (outcome, trashedLocation) = try await store.deleteKeepingRestorePoint(path, method: .vaultTrash)
        XCTAssertEqual(outcome, .movedToVaultTrash(try VaultPath(".trash/Idea.md")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Notes/Idea.md").path))
        try await store.restore(path, fromTrash: try XCTUnwrap(trashedLocation))
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Notes/Idea.md"), encoding: .utf8), "kept")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent(".trash/Idea.md").path))
    }

    func testADeletionToTheSystemTrashCanBeRestoredWhereTheTrashIsReachable() async throws {
        let vault = try TemporaryVault.make(prefix: "Restore", files: ["Trashed.md": "back again"], for: self).root
        let store = VaultStore(root: vault)
        let path = try VaultPath("Trashed.md")
        let (outcome, trashedLocation) = try await store.deleteKeepingRestorePoint(path, method: .systemTrash)
        // A location is offered only where the item can be moved from it; where there is none, nothing claims an undo.
        guard let trashedLocation else {
            XCTAssertEqual(outcome, .movedToSystemTrash)
            return
        }
        try await store.restore(path, fromTrash: trashedLocation)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Trashed.md"), encoding: .utf8), "back again")
    }

    func testRestoringFromAPlaceThatIsGoneFailsInsteadOfPretending() async throws {
        let vault = try TemporaryVault.make(prefix: "Restore", for: self).root
        do {
            try await VaultStore(root: vault).restore(VaultPath("Gone.md"), fromTrash: vault.appendingPathComponent("not-in-any-trash/Gone.md"))
            XCTFail("There is nothing to put back.")
        } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Gone.md").path))
    }

    func testDeletingForGoodLeavesNothingToRestore() async throws {
        let vault = try TemporaryVault.make(prefix: "Restore", files: ["Gone.md": "gone"], for: self).root
        let (outcome, trashedLocation) = try await VaultStore(root: vault).deleteKeepingRestorePoint(VaultPath("Gone.md"), method: .permanent)
        XCTAssertEqual(outcome, .deleted)
        XCTAssertNil(trashedLocation)
    }

    func testRestoringNeverReplacesAnotherNote() async throws {
        let vault = try TemporaryVault.make(prefix: "Restore", files: ["Same.md": "first"], for: self).root
        let store = VaultStore(root: vault)
        let path = try VaultPath("Same.md")
        let (_, trashedLocation) = try await store.deleteKeepingRestorePoint(path, method: .vaultTrash)
        try "second".write(to: vault.appendingPathComponent("Same.md"), atomically: true, encoding: .utf8)
        do {
            try await store.restore(path, fromTrash: try XCTUnwrap(trashedLocation))
            XCTFail("Putting a note back over another one must fail.")
        } catch {}
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Same.md"), encoding: .utf8), "second")
    }
}
