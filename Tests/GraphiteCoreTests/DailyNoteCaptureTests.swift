/**
 * File: DailyNoteCaptureTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A line added to today's daily note without opening it: its form, a note that ends without a line break, a
 *              note made first from the template, the Daily Notes folder and name format, and a note that changed meanwhile.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport

final class DailyNoteCaptureTests: XCTestCase {
    /// 3 December 2026, 14:32 in the time zone the tests write dates in.
    private let timeZone = TimeZone(secondsFromGMT: 0)!
    private lazy var date: Date = {
        var components = DateComponents(year: 2026, month: 12, day: 3, hour: 14, minute: 32)
        components.timeZone = timeZone
        return Calendar(identifier: .gregorian).date(from: components)!
    }()

    private func makeStore(files: [String: String] = [:]) throws -> (store: VaultStore, root: URL) {
        let vault = try TemporaryVault.make(prefix: "CaptureVault", files: files, for: self)
        return (VaultStore(root: vault.root), vault.root)
    }

    func testALineIsABulletWithTheTimeInTheTemplatesFormat() {
        XCTAssertEqual(DailyNoteCapture.line(for: "Call the library", at: date, timeFormat: "HH:mm", timeZone: timeZone), "- 14:32 Call the library")
        XCTAssertEqual(DailyNoteCapture.line(for: "Call the library", at: date, timeFormat: "h:mm a", timeZone: timeZone), "- 2:32 pm Call the library")
        XCTAssertEqual(DailyNoteCapture.line(for: "  Trimmed \n", at: date, timeFormat: "HH:mm", timeZone: timeZone), "- 14:32 Trimmed")
    }

    func testATypedTaskStaysATaskWithTheTimeAfterItsCheckbox() {
        func line(_ text: String) -> String? { DailyNoteCapture.line(for: text, at: date, timeFormat: "HH:mm", timeZone: timeZone) }
        XCTAssertEqual(line("- [ ] Buy milk"), "- [ ] 14:32 Buy milk")
        XCTAssertEqual(line("[ ] Buy milk\nand bread"), "- [ ] 14:32 Buy milk\n  and bread")
        XCTAssertEqual(line("* [x] Paid"), "- [x] 14:32 Paid")
        XCTAssertEqual(line("[x](Paid.md) again"), "- 14:32 [x](Paid.md) again", "A link is no checkbox.")
        XCTAssertEqual(line("[1] as cited"), "- 14:32 [1] as cited")
    }

    func testAnEmptyTextMakesNoLine() {
        XCTAssertNil(DailyNoteCapture.line(for: "", at: date, timeFormat: "HH:mm", timeZone: timeZone))
        XCTAssertNil(DailyNoteCapture.line(for: " \n\t ", at: date, timeFormat: "HH:mm", timeZone: timeZone))
    }

    func testLaterLinesOfATextAreIndentedUnderTheBullet() {
        XCTAssertEqual(DailyNoteCapture.line(for: "Idea\nsecond thought\n\nthird", at: date, timeFormat: "HH:mm", timeZone: timeZone),
                       "- 14:32 Idea\n  second thought\n\n  third")
    }

    func testALineGoesOnALineOfItsOwnWhetherOrNotTheNoteEndedWithOne() {
        XCTAssertEqual(DailyNoteCapture.text(appending: "- a", to: ""), "- a\n")
        XCTAssertEqual(DailyNoteCapture.text(appending: "- b", to: "# Day\n\n- a\n"), "# Day\n\n- a\n- b\n")
        XCTAssertEqual(DailyNoteCapture.text(appending: "- b", to: "# Day\n\n- a"), "# Day\n\n- a\n- b\n", "A note without a final line break gets one first.")
    }

    func testAddingToAnExistingNoteKeepsEverythingInIt() async throws {
        let (store, root) = try makeStore(files: ["Daily/2026-12-03.md": "# Thursday\n- morning"])
        let path = try await DailyNoteCapture.append("Read chapter 4", to: store, date: date, dailyNotes: DailyNoteSettings(folder: "Daily"),
                                                     templates: TemplateSettings(), timeZone: timeZone)
        XCTAssertEqual(path.rawValue, "Daily/2026-12-03.md")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Daily/2026-12-03.md"), encoding: .utf8),
                       "# Thursday\n- morning\n- 14:32 Read chapter 4\n")
    }

    func testAddingToANoteKeepsItsByteOrderMark() async throws {
        let (store, root) = try makeStore()
        let location = root.appendingPathComponent("2026-12-03.md")
        let byteOrderMark = Data([0xEF, 0xBB, 0xBF])
        try (byteOrderMark + Data("Notes\n".utf8)).write(to: location)
        try await DailyNoteCapture.append("first", to: store, date: date, dailyNotes: DailyNoteSettings(), templates: TemplateSettings(), timeZone: timeZone)
        XCTAssertEqual(try Data(contentsOf: location), byteOrderMark + Data("Notes\n- 14:32 first\n".utf8))
    }

    func testTwoCapturesFollowEachOther() async throws {
        let (store, root) = try makeStore(files: ["2026-12-03.md": "Notes\n"])
        for text in ["first", "second"] {
            try await DailyNoteCapture.append(text, to: store, date: date, dailyNotes: DailyNoteSettings(), templates: TemplateSettings(), timeZone: timeZone)
        }
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("2026-12-03.md"), encoding: .utf8), "Notes\n- 14:32 first\n- 14:32 second\n")
    }

    func testAMissingNoteIsMadeInTheDailyNotesFolderAndNameFormat() async throws {
        let (store, root) = try makeStore()
        let settings = DailyNoteSettings(format: "YYYY/MM/DD-ddd", folder: "Journal")
        let path = try await DailyNoteCapture.append("Started", to: store, date: date, dailyNotes: settings, templates: TemplateSettings(), timeZone: timeZone)
        XCTAssertEqual(path.rawValue, "Journal/2026/12/03-Thu.md")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Journal/2026/12/03-Thu.md"), encoding: .utf8), "- 14:32 Started\n")
    }

    func testAMissingNoteStartsFromTheTemplateAndTheLineFollowsIt() async throws {
        let (store, root) = try makeStore(files: ["Templates/Day.md": "# {{title}}\n\n## Log\n\n{{events}}"])
        let settings = DailyNoteSettings(template: "Templates/Day")
        try await DailyNoteCapture.append("Lunch", to: store, date: date, dailyNotes: settings, templates: TemplateSettings(), timeZone: timeZone)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("2026-12-03.md"), encoding: .utf8),
                       "# 2026-12-03\n\n## Log\n\n- 14:32 Lunch\n", "The template's own text first, its events variable empty without a window.")
    }

    /// `{{date}}` was written in the format of the notes' names, folders and all, where Obsidian writes a plain date.
    func testATemplatesDateIsAPlainDateAndTheDaysAroundItAreNamedAsTheirNotes() async throws {
        let (store, root) = try makeStore(files: ["Day.md": "created: {{date}}\n[[{{yesterday}}]] [[{{date+1d}}]] {{date:YYYY}}"])
        let settings = DailyNoteSettings(format: "YYYY/MM/YYYY-MM-DD", template: "Day")
        let path = try await DailyNoteCapture.append("Lunch", to: store, date: date, dailyNotes: settings, templates: TemplateSettings(), timeZone: timeZone)
        XCTAssertEqual(path.rawValue, "2026/12/2026-12-03.md")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(path.rawValue), encoding: .utf8),
                       "created: 2026-12-03\n[[2026/12/2026-12-02]] [[2026/12/2026-12-04]] 2026\n- 14:32 Lunch\n")
    }

    /// Obsidian makes daily notes without a folder of their own in the vault's folder for new notes; Graphite made a second
    /// note of the day at the vault's top level.
    func testWithoutAFolderOfTheirOwnDailyNotesGoToTheFolderForNewNotes() async throws {
        let applicationSettings = #"{"newFileLocation": "folder", "newFileFolderPath": "Inbox"}"#
        let (store, _) = try makeStore(files: [".obsidian/app.json": applicationSettings, "Inbox/2026-12-03.md": "From Obsidian\n"])
        let settings = try await store.dailyNoteSettings()
        let path = try settings.notePath(for: date, timeZone: timeZone)
        XCTAssertEqual(path.rawValue, "Inbox/2026-12-03.md")
        XCTAssertEqual(try settings.notePathsToLookFor(for: date, timeZone: timeZone).map(\.rawValue), ["Inbox/2026-12-03.md", "2026-12-03.md"])
        for daily in ["Inbox/2026-12-03.md", "2026-12-03.md"] {
            XCTAssertNotNil(settings.date(ofNoteAt: try VaultPath(daily), timeZone: timeZone), daily)
        }
        XCTAssertNil(settings.date(ofNoteAt: try VaultPath("Other/2026-12-03.md"), timeZone: timeZone))
        XCTAssertFalse(String(decoding: try settings.mergedConfigurationData(existingData: nil), as: UTF8.self).contains("Inbox"))

        var settingsWithFolder = settings
        settingsWithFolder.folder = "Daily"
        XCTAssertEqual(try settingsWithFolder.notePathsToLookFor(for: date, timeZone: timeZone).map(\.rawValue), ["Daily/2026-12-03.md"])
        XCTAssertNil(settingsWithFolder.date(ofNoteAt: path, timeZone: timeZone))
    }

    /// With `daily` typed for the folder `Daily`, no day had a dot in the calendar and there was no previous or next daily note.
    func testTheDailyNotesFolderIsReadAsTheVaultSpellsIt() async throws {
        let (store, root) = try makeStore(files: [".obsidian/daily-notes.json": #"{"folder": "daily"}"#, "Daily/2026-12-03.md": "x"])
        // A disk that tells capitals apart has no such folder.
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent("daily").path) else { return }
        let settings = try await store.dailyNoteSettings()
        XCTAssertEqual(settings.folder, "Daily")
        XCTAssertNotNil(settings.date(ofNoteAt: try VaultPath("Daily/2026-12-03.md"), timeZone: timeZone))
    }

    func testAFolderForNewNotesTheVaultDoesNotHaveLeavesDailyNotesAtTheTopLevel() async throws {
        let (store, _) = try makeStore(files: [".obsidian/app.json": #"{"newFileLocation": "folder", "newFileFolderPath": "Gone"}"#])
        let settings = try await store.dailyNoteSettings()
        XCTAssertEqual(try settings.notePath(for: date, timeZone: timeZone).rawValue, "2026-12-03.md")
    }

    func testATemplateThatIsNotInTheVaultRefusesTheCaptureAndMakesNoNote() async throws {
        let (store, root) = try makeStore()
        do {
            try await DailyNoteCapture.append("x", to: store, date: date, dailyNotes: DailyNoteSettings(template: "Missing"), templates: TemplateSettings(), timeZone: timeZone)
            XCTFail("A missing template refuses")
        } catch let error as DailyNoteCaptureError {
            guard case .templateMissing(let templatePath) = error else { return XCTFail("Wrong error: \(error)") }
            XCTAssertTrue(templatePath.contains("Missing"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("2026-12-03.md").path))
    }

    func testANoteThatIsNotTextIsLeftAlone() async throws {
        let (store, root) = try makeStore()
        let bytes = Data([0xFF, 0xFE, 0xFD])
        try bytes.write(to: root.appendingPathComponent("2026-12-03.md"))
        do {
            try await DailyNoteCapture.append("x", to: store, date: date, dailyNotes: DailyNoteSettings(), templates: TemplateSettings(), timeZone: timeZone)
            XCTFail("A note that is not UTF-8 is refused")
        } catch {}
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("2026-12-03.md")), bytes)
    }

    func testEmptyTextWritesNothing() async throws {
        let (store, root) = try makeStore()
        do {
            try await DailyNoteCapture.append("  ", to: store, date: date, dailyNotes: DailyNoteSettings(), templates: TemplateSettings(), timeZone: timeZone)
            XCTFail("Nothing to add")
        } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("2026-12-03.md").path))
    }

    func testTheAppliedTemplateStepOfTheWindowIsUsedForANewNote() async throws {
        let (store, root) = try makeStore(files: ["T.md": "{{events}}"])
        try await DailyNoteCapture.append("x", to: store, date: date, dailyNotes: DailyNoteSettings(template: "T"), templates: TemplateSettings(),
                                          timeZone: timeZone) { rendered, _ in CalendarTemplateVariable.filled(rendered, eventList: "- 09:00 Lecture\n") }
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("2026-12-03.md"), encoding: .utf8), "- 09:00 Lecture\n- 14:32 x\n")
    }

    /// The index knows a note by the spelling its folder has on the disk.
    func testANoteMadeInAFolderTheSettingsSpellInOtherCapitalsHasTheFoldersSpelling() async throws {
        let (store, _) = try makeStore(files: ["Journal/Here.md": "text"])
        let path = try await DailyNoteCapture.append("Read chapter 4", to: store, date: date, dailyNotes: DailyNoteSettings(folder: "journal/2026"),
                                                     templates: TemplateSettings(), timeZone: timeZone)
        XCTAssertEqual(path, try VaultPath("Journal/2026/2026-12-03.md"))
    }
}
