/**
 * File: DailyNoteCaptureTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A line added to today's daily note without opening it: its form, a note that ends without a line break, a
 *              note made first from the template, the Daily Notes folder and name format, and a note that changed meanwhile.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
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
}
