/**
 * File: WorkspaceDailyNoteLanguageTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: Opening daily notes in a vault whose Obsidian uses another language (HUNT-154), or keeps them in the folder for new notes, makes no
 *              second note.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class WorkspaceDailyNoteLanguageTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private let settingsFile = [".obsidian/daily-notes.json": #"{"format": "dddd, DD. MMMM YYYY"}"#]

    override func tearDown() async throws {
        testBed.tearDown()
    }

    private func day(_ year: Int, _ month: Int, _ dayOfMonth: Int) throws -> Date {
        try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: dayOfMonth, hour: 12)))
    }

    /// A file the vault held when it opened reaches the index a moment later.
    private func waitUntilIndexed(_ rawPath: String, in workspace: WorkspaceModel) async throws {
        let path = try VaultPath(rawPath)
        let index = try XCTUnwrap(workspace.index)
        try await waitUntil("\(rawPath) reaches the index") { try await index.paths(inside: .root).contains(path) }
    }

    private func notes(in vault: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in name.hasSuffix(".md") }.sorted()
    }

    func testOpeningTheDayFindsTheGermanNoteAndMakesNoSecond() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: settingsFile.merging(["Sonntag, 01. November 2026.md": "Geschrieben von Obsidian\n"]) { first, _ in first })
        workspace.preferences.dateNames.language = .named("de")

        await workspace.openDailyNote(for: try day(2026, 11, 1))

        XCTAssertEqual(try notes(in: vault), ["Sonntag, 01. November 2026.md"], "With the setting, the existing file opens.")
        XCTAssertEqual(workspace.selection?.rawValue, "Sonntag, 01. November 2026.md")
    }

    func testADailyNoteWithoutAFolderOpensFromTheFolderForNewNotesOrTheTopLevel() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            ".obsidian/app.json": #"{"newFileLocation": "folder", "newFileFolderPath": "Inbox"}"#,
            "Inbox/2026-11-01.md": "From Obsidian\n", "2026-11-02.md": "Made before\n",
        ])
        await workspace.openDailyNote(for: try day(2026, 11, 1))
        XCTAssertEqual(workspace.selection?.rawValue, "Inbox/2026-11-01.md")
        await workspace.openDailyNote(for: try day(2026, 11, 2))
        XCTAssertEqual(workspace.selection?.rawValue, "2026-11-02.md")
        XCTAssertEqual(try notes(in: vault), ["2026-11-02.md"])

        var settings = workspace.vaultSettings
        settings.newNoteLocation = .vaultFolder
        await workspace.updateVaultSettings(settings)
        await workspace.openDailyNote(for: try day(2026, 11, 3))
        XCTAssertEqual(workspace.selection?.rawValue, "2026-11-03.md", "The folder follows the vault's setting at once.")
    }

    /// Obsidian or Siri made the folder for new notes, and today's note in it, after the vault opened: the day got a second note
    /// at the top level.
    func testAFolderForNewNotesMadeAfterTheVaultOpenedIsLookedIn() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            ".obsidian/app.json": #"{"newFileLocation": "folder", "newFileFolderPath": "Inbox"}"#,
        ])
        XCTAssertEqual(workspace.dailyNoteSettings.folderForNewNotes, "", "There is no such folder yet.")
        let inbox = vault.appendingPathComponent("Inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        try Data("From Obsidian\n".utf8).write(to: inbox.appendingPathComponent("2026-11-01.md"))

        await workspace.openDailyNote(for: try day(2026, 11, 1))
        XCTAssertEqual(workspace.selection?.rawValue, "Inbox/2026-11-01.md")
        try Data("From Obsidian\n".utf8).write(to: inbox.appendingPathComponent("2026-11-02.md"))
        let isCaptured = await workspace.captureIntoTodaysNote("Call the library", on: try day(2026, 11, 2))
        XCTAssertTrue(isCaptured)
        XCTAssertEqual(try notes(in: vault), [], "No second note at the top level.")
        XCTAssertTrue(try String(contentsOf: inbox.appendingPathComponent("2026-11-02.md"), encoding: .utf8).contains("Call the library"))
    }

    /// Settings that cannot be read a second time leave the vault's daily notes working as they did.
    func testSettingsThatBecomeUnreadableStayAsTheyWereRead() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [".obsidian/daily-notes.json": #"{"folder": "Days"}"#])
        try Data(count: 1_100_000).write(to: vault.appendingPathComponent(".obsidian/daily-notes.json")) // Over the 1 MiB such a file may hold.
        await workspace.openDailyNote(for: try day(2026, 11, 1))
        XCTAssertEqual(workspace.selection?.rawValue, "Days/2026-11-01.md")
    }

    /// English stays the default, so a vault's existing names are found and no setting is needed for them.
    /// A sync writes the settings file while the vault is open, and the person opens today's note meanwhile. Read as the
    /// defaults, half of the file made a second daily note at the top level, without its template.
    func testADailyNoteMadeWhileItsSettingsFileIsHalfWrittenGoesWhereItBelongs() async throws {
        let written = #"{"folder": "Journal", "template": "Day"}"#
        let (workspace, vault) = try await testBed.openedWorkspace(files: [".obsidian/daily-notes.json": written, "Day.md": "from the template"])
        try Data(written.utf8.dropLast(12)).write(to: vault.appendingPathComponent(".obsidian/daily-notes.json"))
        let date = try day(2026, 12, 23)
        await workspace.openDailyNote(for: date)
        XCTAssertEqual(workspace.selection, try VaultPath("Journal/2026-12-23.md"))
        XCTAssertEqual(workspace.markdownSession?.text, "from the template")
        XCTAssertNil(workspace.errorMessage)
    }

    func testEnglishIsTheDefaultAndFindsAVaultsEnglishNote() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: settingsFile.merging(["Sunday, 01. November 2026.md": "x\n"]) { first, _ in first })
        XCTAssertEqual(workspace.preferences.dateNames.language, .english)
        await workspace.openDailyNote(for: try day(2026, 11, 1))
        XCTAssertEqual(try notes(in: vault), ["Sunday, 01. November 2026.md"])
    }

    func testANoteNamedBeforeTheLanguageChangedOpensInsteadOfASecond() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: settingsFile.merging(["Sunday, 01. November 2026.md": "x\n"]) { first, _ in first })
        workspace.preferences.dateNames.language = .named("de")
        await workspace.openDailyNote(for: try day(2026, 11, 1))
        XCTAssertEqual(try notes(in: vault), ["Sunday, 01. November 2026.md"])
        XCTAssertEqual(workspace.selection?.rawValue, "Sunday, 01. November 2026.md")

        await workspace.openDailyNote(for: try day(2026, 11, 2))
        XCTAssertEqual(try notes(in: vault), ["Montag, 02. November 2026.md", "Sunday, 01. November 2026.md"], "A new note has the language chosen.")
    }

    /// Obsidian writes `Sep.` where Foundation has `Sept.`: the note is found by its date, not made again.
    func testAnAbbreviationOfObsidiansFindsItsNote() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            ".obsidian/daily-notes.json": #"{"format": "DD. MMM YYYY"}"#, "01. Sep. 2026.md": "x\n",
        ])
        workspace.preferences.dateNames.language = .named("de")
        try await waitUntilIndexed("01. Sep. 2026.md", in: workspace)
        await workspace.openDailyNote(for: try day(2026, 9, 1))
        XCTAssertEqual(try notes(in: vault), ["01. Sep. 2026.md"])
    }

    func testPreviousAndNextMoveAcrossNamesInBothLanguages() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: settingsFile.merging([
            "Freitag, 30. Oktober 2026.md": "x\n", "Sunday, 01. November 2026.md": "x\n", "Dienstag, 03. November 2026.md": "x\n",
        ]) { first, _ in first })
        workspace.preferences.dateNames.language = .named("de")
        try await waitUntilIndexed("Dienstag, 03. November 2026.md", in: workspace)
        await workspace.open(try VaultPath("Sunday, 01. November 2026.md"))

        await workspace.openAdjacentDailyNote(forward: true)
        XCTAssertEqual(workspace.selection?.rawValue, "Dienstag, 03. November 2026.md")
        await workspace.openAdjacentDailyNote(forward: false)
        await workspace.openAdjacentDailyNote(forward: false)
        XCTAssertEqual(workspace.selection?.rawValue, "Freitag, 30. Oktober 2026.md")
    }

    /// `2026-11-02 Review.md` was found as that day's note, and opening the day opened Review.
    func testOpeningTheDayDoesNotOpenAnOrdinaryNoteOfThatDate() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            ".obsidian/daily-notes.json": #"{"format": "YYYY-MM-DD ddd"}"#, "2026-11-02 Review.md": "x\n",
        ])
        workspace.preferences.dateNames.language = .named("de")
        workspace.preferences.dateNames.language = .english
        try await waitUntilIndexed("2026-11-02 Review.md", in: workspace)

        await workspace.openDailyNote(for: try day(2026, 11, 2))

        XCTAssertEqual(try notes(in: vault), ["2026-11-02 Mon.md", "2026-11-02 Review.md"])
        XCTAssertEqual(workspace.selection?.rawValue, "2026-11-02 Mon.md")
    }

    /// Opening November 15 opened the March note, so typing went into the wrong file.
    func testOpeningADayDoesNotOpenTheNoteOfAnotherMonth() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            ".obsidian/daily-notes.json": #"{"format": "MMM DD YYYY"}"#, "Mar 15 2024.md": "x\n",
        ])
        workspace.preferences.dateNames.language = .named("fi")
        try await waitUntilIndexed("Mar 15 2024.md", in: workspace)

        await workspace.openDailyNote(for: try day(2024, 11, 15))

        XCTAssertNotEqual(workspace.selection?.rawValue, "Mar 15 2024.md")
        XCTAssertEqual(try notes(in: vault).count, 2)
        await workspace.openDailyNote(for: try day(2024, 3, 15))
        XCTAssertEqual(workspace.selection?.rawValue, "Mar 15 2024.md")
    }

    func testTheLanguageIsKeptOnTheDeviceWithTheOnesBeforeIt() throws {
        let suiteName = "WorkspaceDailyNoteLanguageTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = GraphitePreferences(defaults: defaults)
        XCTAssertEqual(preferences.dateNames.language, .english)
        XCTAssertEqual(preferences.dateNames.readingLanguages, [.english])
        preferences.dateNames.language = .named("de")
        preferences.dateNames.language = .named("fr")

        let reopened = GraphitePreferences(defaults: defaults)
        XCTAssertEqual(reopened.dateNames.language.id, "fr")
        XCTAssertEqual(reopened.dateNames.readingLanguages.map(\.id), ["fr", "de", "en"], "Notes in German are still found after moving on from it.")
    }
}
