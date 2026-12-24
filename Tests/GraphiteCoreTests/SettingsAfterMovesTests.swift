/**
 * File: SettingsAfterMovesTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The folders and notes the vault's settings name are followed when they are renamed or moved.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

final class SettingsAfterMovesTests: XCTestCase {
    func testTheSettingsThatNameAMovedFolderOrNoteFollowIt() async throws {
        let applicationFile = "{\n  \"attachmentFolderPath\": \"courses/Media\",\n  \"foldHeading\": true,\n  \"newFileFolderPath\": \"Inbox\"\n}"
        let vault = try TemporaryVault.make(files: [
            ".obsidian/app.json": applicationFile,
            ".obsidian/daily-notes.json": #"{"folder": "Journal", "template": "Courses/Day"}"#,
            ".obsidian/graphite-calendar.json": #"{"eventNoteFolders": {"Courses": "Courses/Events"}, "copiedBase": {"file": "Courses/Plan.base", "view": "Courses"}}"#,
        ], for: self)
        let store = VaultStore(root: vault.root)

        let followedFolder = try await store.followMoveInSettings(from: VaultPath("Courses"), to: VaultPath("Archive/2026"))
        let followedTemplate = try await store.followMoveInSettings(from: VaultPath("Archive/2026/Day.md"), to: VaultPath("Archive/2026/Daily.md"))
        let followedAnother = try await store.followMoveInSettings(from: VaultPath("Jour"), to: VaultPath("Diary"))

        XCTAssertTrue(followedFolder && followedTemplate)
        XCTAssertFalse(followedAnother, "Only the start of a name is no folder of it.")
        XCTAssertEqual(try String(contentsOf: vault.root.appendingPathComponent(".obsidian/app.json"), encoding: .utf8),
                       applicationFile.replacingOccurrences(of: "courses/Media", with: "Archive/2026/Media"))
        let dailyNotes = try await store.dailyNoteSettings()
        XCTAssertEqual(dailyNotes, DailyNoteSettings(folder: "Journal", template: "Archive/2026/Daily"))
        let calendar = try await store.calendarSettings(), calendarCopy = try await store.calendarCopySettings()
        XCTAssertEqual(calendar.eventNoteFolders, ["Courses": "Archive/2026/Events"])
        XCTAssertEqual(calendarCopy, CalendarCopySettings(basePath: try VaultPath("Archive/2026/Plan.base"), viewName: "Courses"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.root.appendingPathComponent(".obsidian/templates.json").path))
    }

    /// Renaming the note `Journal.md` took the daily notes' folder `Journal` to a folder of the note's new name, and renaming
    /// the folder `Day` took the template `Day.md` with it.
    func testANoteAndAFolderOfOneNameMoveApart() async throws {
        let written = #"{"folder": "Journal", "template": "Day"}"#
        let vault = try TemporaryVault.make(files: [".obsidian/daily-notes.json": written], for: self)
        let store = VaultStore(root: vault.root)
        let followedNote = try await store.followMoveInSettings(from: VaultPath("Journal.md"), to: VaultPath("Diary.md"))
        let followedFolder = try await store.followMoveInSettings(from: VaultPath("Day"), to: VaultPath("Days"))
        XCTAssertFalse(followedNote || followedFolder)
        XCTAssertEqual(try String(contentsOf: vault.root.appendingPathComponent(".obsidian/daily-notes.json"), encoding: .utf8), written)
    }

    /// A disk that tells capitals apart can have `Media` and `media`: only the one that moved is followed.
    func testASettingInOtherCapitalsIsFollowedUnlessAnItemIsStillThere() throws {
        let oldPath = try VaultPath("media"), newPath = try VaultPath("Pictures")
        func place(of setting: String, stillThere: Set<String>) -> String? {
            VaultStore.placeAfterMove(of: setting, namesNote: false, from: oldPath, to: newPath) { place in stillThere.contains(place) }
        }
        XCTAssertEqual(place(of: "Media/2026", stillThere: []), "Pictures/2026")
        XCTAssertNil(place(of: "Media/2026", stillThere: ["Media"]))
        XCTAssertEqual(place(of: "media/2026", stillThere: ["Media"]), "Pictures/2026")
    }

    func testAFolderBesideEachNoteAndAFileThatIsNoObjectStayAsTheyAre() async throws {
        let vault = try TemporaryVault.make(files: [
            ".obsidian/app.json": #"{"attachmentFolderPath": "./Media"}"#, ".obsidian/templates.json": "[\"Media\"]",
        ], for: self)
        let store = VaultStore(root: vault.root)
        let followed = try await store.followMoveInSettings(from: VaultPath("Media"), to: VaultPath("Pictures"))
        XCTAssertFalse(followed)
        XCTAssertEqual(try String(contentsOf: vault.root.appendingPathComponent(".obsidian/app.json"), encoding: .utf8), #"{"attachmentFolderPath": "./Media"}"#)
        XCTAssertEqual(try String(contentsOf: vault.root.appendingPathComponent(".obsidian/templates.json"), encoding: .utf8), "[\"Media\"]")
    }
}
