/**
 * File: TemplateTests.swift
 * -------------------------
 * Layer: Tests
 * Description: Moment date formats, and the variables and templates that use them.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 25/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MomentDateFormatTests: XCTestCase {
    private let zurich = TimeZone(identifier: "Europe/Zurich")!

    /// Thursday 24 September 2026, 09:05:07.250 in Zurich.
    private var sample: Date {
        var components = DateComponents(year: 2026, month: 9, day: 24, hour: 9, minute: 5, second: 7, nanosecond: 250_000_000)
        components.timeZone = zurich
        return Calendar(identifier: .gregorian).date(from: components)!
    }

    private func formatted(_ format: String) -> String {
        MomentDateFormat.string(from: sample, format: format, timeZone: zurich)
    }

    func testFormatsDatesAsMomentDoes() {
        XCTAssertEqual(formatted("YYYY-MM-DD"), "2026-09-24")
        XCTAssertEqual(formatted("dddd, MMMM Do YYYY"), "Thursday, September 24th 2026")
        XCTAssertEqual(formatted("ddd D MMM YY"), "Thu 24 Sep 26")
        XCTAssertEqual(formatted("HH:mm:ss.SSS"), "09:05:07.250")
        XCTAssertEqual(formatted("h:mm a"), "9:05 am")
        XCTAssertEqual(formatted("[Week] W, GGGG"), "Week 39, 2026", "ISO week")
        XCTAssertEqual(formatted("[Day] DDDD of YYYY, Q[th quarter]"), "Day 267 of 2026, 3th quarter",
                       "Text in brackets is kept as written, even after a token.")
        XCTAssertEqual(formatted("YYYY/MM/YYYY-MM-DD"), "2026/09/2026-09-24", "Folders by year and month.")
        XCTAssertEqual(formatted("LL"), "September 24, 2026")
        XCTAssertEqual(formatted("E e d"), "4 4 4")
        XCTAssertEqual(formatted("Z"), "+02:00")
        XCTAssertEqual(formatted("kk"), "09")
    }

    func testLowerCaseLongFormatsAreTheShortForms() {
        XCTAssertEqual(formatted("l"), "9/24/2026")
        XCTAssertEqual(formatted("ll"), "Sep 24, 2026")
        XCTAssertEqual(formatted("lll"), "Sep 24, 2026 9:05 AM")
        XCTAssertEqual(formatted("llll"), "Thu, Sep 24, 2026 9:05 AM")
        XCTAssertEqual(formatted("LT"), "9:05 AM")
        XCTAssertEqual(formatted("LTS"), "9:05:07 AM")
    }

    func testBackslashWritesTheTokenAfterItAsText() {
        XCTAssertEqual(formatted("YYYY-MM-DD \\W\\e\\e\\k"), "2026-09-24 Week")
        XCTAssertEqual(formatted("\\YYYY YYYY"), "YYYY 2026", "The whole token after a backslash is text.")
        XCTAssertEqual(formatted("\\LL"), "LL", "A long format after a backslash is not expanded.")
        XCTAssertEqual(formatted("\\[YYYY]"), "[2026]", "An escaped bracket opens no bracketed text.")
        XCTAssertEqual(formatted("D\\-M\\"), "24-9", "A backslash at the end writes nothing.")
        XCTAssertEqual(formatted("[abc"), "[ambc", "A bracket with no end stands alone, and the rest is a format.")
        XCTAssertEqual(formatted("[a[b]"), "[amb", "A second opening bracket ends the first one's reach.")
    }

    func testMomentTokensBeyondTheCommonOnes() {
        XCTAssertEqual(formatted("S SS SSS SSSS SSSSSS SSSSSSSSS"), "2 25 250 2500 250000 250000000")
        XCTAssertEqual(formatted("z|zz"), "|", "Moment writes no zone name for a local time.")
        XCTAssertEqual(formatted("N NNNN NNNNN"), "AD Anno Domini AD")
        XCTAssertEqual(formatted("y yyyy yo"), "2026 2026 2026th")
        XCTAssertEqual(formatted("YYYYY YYYYYY"), "02026 +002026")
        XCTAssertEqual(formatted("ggggg GGGGG"), "02026 02026")
    }

    func testAReaderPreparedOnceReadsTheSameDaysAsReadingEachName() throws {
        let formats = ["YYYY-MM-DD", "DD.MM.YYYY", "dddd, MMMM Do YYYY", "ll", "YY-M-D"]
        let names = ["2026-09-24", "24.09.2026", "Thursday, September 24th 2026", "Sep 24, 2026", "26-9-24", "Meeting notes", "2026-04-31", "2026-09-24 09"]
        for format in formats {
            let reader = try XCTUnwrap(MomentDateReader(format: format), format)
            for name in names {
                XCTAssertEqual(reader.date(from: name, timeZone: zurich), MomentDateFormat.date(from: name, format: format, timeZone: zurich), "\(format) reading \(name)")
            }
        }
        XCTAssertNil(MomentDateReader(format: "YYYY-MM-DD HH"), "Hours are not read.")
    }

    func testDailyNotesOfAFolderAreReadWithOneReader() throws {
        let settings = DailyNoteSettings(format: "YYYY-MM-DD", folder: "Daily", template: "", opensOnStartup: false)
        let reader = try XCTUnwrap(MomentDateReader(format: settings.format))
        let paths = try ["Daily/2026-09-24.md", "Daily/2026-09-25.md", "Daily/notes.md", "Other/2026-09-24.md", "Daily/2026-09-24.png"].map { path in try VaultPath(path) }

        let dated = paths.compactMap { path in settings.date(ofNoteAt: path, using: reader, timeZone: zurich) }

        XCTAssertEqual(dated.count, 2)
        XCTAssertEqual(settings.date(ofNoteAt: paths[0], timeZone: zurich), dated.first)
    }

    func testOrdinalsAndTwelveHourClock() {
        let calendar = Calendar(identifier: .gregorian)
        var components = DateComponents(year: 2026, month: 1, day: 11, hour: 0, minute: 30)
        components.timeZone = zurich
        let date = calendar.date(from: components)!
        XCTAssertEqual(MomentDateFormat.string(from: date, format: "Do hh:mm A kk", timeZone: zurich), "11th 12:30 AM 24")
        components.day = 22
        XCTAssertEqual(MomentDateFormat.string(from: calendar.date(from: components)!, format: "Do", timeZone: zurich), "22nd")
    }

    func testReadsDatesBack() throws {
        let formats = ["YYYY-MM-DD", "DD.MM.YYYY", "YYYY/MM/YYYY-MM-DD", "dddd, MMMM Do YYYY", "YY-M-D", "ll", "\\D\\a\\y YYYY-MM-DD",
                       "yyyy-MM-DD", "dd DD.MM.yy", "Y-M-D",
                       "gggg/[W]ww/YYYY-MM-DD", "GGGG-[W]WW-E YYYY-MM-DD", "YYYY/[Q]Q/YYYY-MM-DD", "DDDD YYYY-MM-DD", "DDD e d w W gg GG YYYY-MM-DD"]
        for format in formats {
            let text = formatted(format)
            let date = try XCTUnwrap(MomentDateFormat.date(from: text, format: format, timeZone: zurich), format)
            XCTAssertEqual(MomentDateFormat.string(from: date, format: "YYYY-MM-DD", timeZone: zurich), "2026-09-24", format)
        }
        XCTAssertNil(MomentDateFormat.date(from: "2026-04-31", format: "YYYY-MM-DD", timeZone: zurich), "No 31 April.")
        XCTAssertNil(MomentDateFormat.date(from: "Meeting notes", format: "YYYY-MM-DD", timeZone: zurich))
        XCTAssertNil(MomentDateFormat.date(from: "2026/W12/2026-09-24", format: "gggg/[W]ww/YYYY-MM-DD", timeZone: zurich), "Another week's folder.")
        XCTAssertNil(MomentDateFormat.date(from: "2026-09-24 09", format: "YYYY-MM-DD HH", timeZone: zurich), "Hours are not read.")
    }
}

final class TemplateTests: XCTestCase {
    private let zurich = TimeZone(identifier: "Europe/Zurich")!

    private var sample: Date {
        var components = DateComponents(year: 2026, month: 9, day: 24, hour: 14, minute: 30)
        components.timeZone = zurich
        return Calendar(identifier: .gregorian).date(from: components)!
    }

    func testFillsInTemplateVariables() {
        let template = "# {{title}}\nCreated {{date}} at {{time}}\n{{DATE:dddd}} {{ time : h A }}\nPrevious: [[{{yesterday}}]] Next: [[{{date+1d:YYYY-MM-DD}}]] Week later: {{date+1w}}\n{{unknown}}"
        XCTAssertEqual(TemplateRenderer.render(template, title: "Signals", date: sample, dateFormat: "YYYY-MM-DD", timeFormat: "HH:mm", timeZone: zurich), """
            # Signals
            Created 2026-09-24 at 14:30
            Thursday 2 PM
            Previous: [[2026-09-23]] Next: [[2026-09-25]] Week later: 2026-10-01
            {{unknown}}
            """)
    }

    func testDateOffsetsUseTheRequestedTimeZoneAcrossDaylightSaving() throws {
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = newYork
        let beforeSpringChange = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 3, day: 8, hour: 12)))
        let rendered = TemplateRenderer.render("{{date+1d:YYYY-MM-DD HH:mm}}", title: "", date: beforeSpringChange,
                                               dateFormat: "YYYY-MM-DD", timeFormat: "HH:mm", timeZone: newYork)
        XCTAssertEqual(rendered, "2025-03-09 12:00")
    }

    func testOffsetsTooLargeToRepresentKeepTheirSourceInsteadOfCrashing() {
        for unit in ["w", "Q", "y", "d"] {
            let template = "{{date+\(Int.max)\(unit):YYYY-MM-DD}}"
            XCTAssertEqual(TemplateRenderer.render(template, title: "", date: sample,
                                                   dateFormat: "YYYY-MM-DD", timeFormat: "HH:mm", timeZone: zurich), template)
        }
    }

    func testReadsAndWritesPluginSettings() throws {
        let templates = TemplateSettings(configurationData: Data(#"{"folder": "/Templates/", "dateFormat": "", "extra": 1}"#.utf8))
        XCTAssertEqual(templates, TemplateSettings(folder: "Templates", dateFormat: "YYYY-MM-DD", timeFormat: "HH:mm"))
        let written = try templates.mergedConfigurationData(existingData: Data(#"{"extra": 1}"#.utf8))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: written) as? [String: Any])
        XCTAssertEqual(object["extra"] as? Int, 1, "Keys Graphite does not know are kept.")
        XCTAssertEqual(object["folder"] as? String, "Templates")

        let daily = DailyNoteSettings(configurationData: Data(#"{"folder": "Journal", "format": "", "template": "Templates/Daily", "autorun": true}"#.utf8))
        XCTAssertEqual(daily.format, "YYYY-MM-DD")
        XCTAssertEqual(daily.templatePath, try VaultPath("Templates/Daily.md"))
        XCTAssertTrue(daily.opensOnStartup)
        XCTAssertEqual(DailyNoteSettings(configurationData: nil), DailyNoteSettings())
    }

    /// The file keeps Obsidian's layout, so a synced or versioned vault sees the one line that changed.
    func testAChangedPluginSettingLeavesTheRestOfTheFileAsObsidianWroteIt() throws {
        let written = "{\n  \"template\": \"Day\",\n  \"folder\": \"Journal\",\n  \"extra\": [\n    1.0\n  ],\n  \"format\": \"\",\n  \"autorun\": false\n}"
        var settings = DailyNoteSettings(configurationData: Data(written.utf8))
        XCTAssertEqual(String(decoding: try settings.mergedConfigurationData(existingData: Data(written.utf8)), as: UTF8.self), written)
        settings.folder = "Days"
        XCTAssertEqual(String(decoding: try settings.mergedConfigurationData(existingData: Data(written.utf8)), as: UTF8.self),
                       written.replacingOccurrences(of: "Journal", with: "Days"))

        let calendar = CalendarSettings(eventNoteFolders: ["Lectures": "Courses"])
        XCTAssertTrue(String(decoding: try calendar.mergedConfigurationData(existingData: nil), as: UTF8.self)
            .contains("  \"eventNoteFolders\": {\n    \"Lectures\": \"Courses\"\n  },\n"))
    }

    func testDailyNotePathsAndDates() throws {
        let settings = DailyNoteSettings(format: "YYYY/MM/YYYY-MM-DD", folder: "Journal")
        let path = try settings.notePath(for: sample, timeZone: zurich)
        XCTAssertEqual(path.rawValue, "Journal/2026/09/2026-09-24.md")
        let date = try XCTUnwrap(settings.date(ofNoteAt: path, timeZone: zurich))
        XCTAssertEqual(MomentDateFormat.string(from: date, format: "YYYY-MM-DD", timeZone: zurich), "2026-09-24")
        XCTAssertNil(settings.date(ofNoteAt: try VaultPath("Journal/2026/09/Plans.md"), timeZone: zurich))
        XCTAssertNil(settings.date(ofNoteAt: try VaultPath("Other/2026/09/2026-09-24.md"), timeZone: zurich))
        XCTAssertEqual(try DailyNoteSettings().notePath(for: sample, timeZone: zurich).rawValue, "2026-09-24.md")
    }

    func testMergesTemplatePropertiesIntoTheNote() {
        let note = [NoteProperty(key: "tags", value: .list(["course"])), NoteProperty(key: "status", value: .text("draft")), NoteProperty(key: "due", value: .empty)]
        let template = [NoteProperty(key: "tags", value: .list(["lecture", "course"])), NoteProperty(key: "status", value: .text("todo")),
                        NoteProperty(key: "due", value: .date("2026-10-01")), NoteProperty(key: "reviewed", value: .checkbox(false))]
        XCTAssertEqual(TemplateInsertion.mergedProperties(note: note, template: template), [
            NoteProperty(key: "tags", value: .list(["course", "lecture"])),
            NoteProperty(key: "status", value: .text("draft")),
            NoteProperty(key: "due", value: .date("2026-10-01")),
            NoteProperty(key: "reviewed", value: .checkbox(false)),
        ])
    }

    private func applying(_ edit: MarkdownTextEdit, to text: String) -> String {
        (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testInsertsTheBodyAtTheCursorAndMergesProperties() {
        let note = "---\ntags:\n  - course\n---\nIntro\n\nEnd"
        let cursor = NSRange(location: (note as NSString).range(of: "\n\nEnd").location, length: 0)
        let template = "---\ntags:\n  - lecture\ncourse: Signals\n---\n## Summary\n"
        let edit = TemplateInsertion.edit(inserting: template, into: note, at: cursor)
        let result = applying(edit, to: note)
        XCTAssertEqual(result, "---\ntags:\n  - course\n  - lecture\ncourse: Signals\n---\nIntro## Summary\n\n\nEnd")
        XCTAssertEqual((result as NSString).substring(to: edit.selectionAfter.location).hasSuffix("## Summary\n"), true)
    }

    func testPropertiesOfATemplateLeftOutOfANoteWhoseOwnCannotBeReadAreNamed() {
        let template = "---\ncourse: Signals\nstatus: draft\n---\n## Summary\n"
        for unreadable in ["---\ntitle: \"open\nstatus: [a\n---\nText\n", "---\n- a list\n---\nText\n"] {
            let edit = TemplateInsertion.edit(inserting: template, into: unreadable, at: NSRange(location: (unreadable as NSString).length, length: 0))
            XCTAssertEqual(applying(edit, to: unreadable), unreadable + "## Summary\n", "The note's own properties are not written over.")
            XCTAssertEqual(TemplateInsertion.propertiesLeftOut(inserting: template, into: unreadable), ["course", "status"])
            XCTAssertEqual(TemplateInsertion.propertiesLeftOut(inserting: "## Summary\n", into: unreadable), [])
        }
        for readable in ["", "Text", "---\na: 1\n---\nText", "---\n---\nText"] {
            XCTAssertEqual(TemplateInsertion.propertiesLeftOut(inserting: template, into: readable), [], readable)
        }
    }

    func testTemplatesWithoutPropertiesGoInAsWritten() {
        let edit = TemplateInsertion.edit(inserting: "- [ ] Review\n", into: "---\na: 1\n---\n", at: NSRange(location: 0, length: 0))
        XCTAssertEqual(edit.range, NSRange(location: 13, length: 0), "Never inside the note's frontmatter.")
        XCTAssertEqual(edit.replacement, "- [ ] Review\n")
        let empty = TemplateInsertion.edit(inserting: "---\ntype: daily\n---\n# Today\n", into: "", at: NSRange(location: 0, length: 0))
        XCTAssertEqual(applying(empty, to: ""), "---\ntype: daily\n---\n# Today\n")
    }

    /// The comments of a template's properties, the first zero of a telephone number and the last of `1.10` were gone in the note.
    func testPropertiesOnlyTheTemplateHasGoInAsTheTemplateWritesThem() {
        let templateProperties = "# of the course\nstatus: todo # todo or done\nphone: 0262033844\nversion: 1.10\nsummary: |\n  one\n  two\n"
        let template = "---\n" + templateProperties + "---\nText\n"
        func inserted(into note: String) -> String {
            applying(TemplateInsertion.edit(inserting: template, into: note, at: NSRange(location: (note as NSString).length, length: 0)), to: note)
        }
        XCTAssertEqual(inserted(into: ""), template)
        XCTAssertEqual(inserted(into: "Intro\n"), "---\n" + templateProperties + "---\nIntro\nText\n")
        XCTAssertEqual(inserted(into: "---\ntitle: x # own\n---\nIntro\n"), "---\ntitle: x # own\n" + templateProperties + "---\nIntro\nText\n")
        XCTAssertEqual(inserted(into: "---\nPhone:\nstatus: done\n---\n"),
                       "---\nPhone: 0262033844\nstatus: done\nversion: 1.10\nsummary: |\n  one\n  two\n---\nText\n", "A property without a value takes the template's.")
        let withoutItsAnchor = TemplateInsertion.edit(inserting: "---\na: &same x\nb: *same\n---\n", into: "---\na: y\n---\n", at: NSRange(location: 0, length: 0))
        XCTAssertEqual(applying(withoutItsAnchor, to: "---\na: y\n---\n"), "---\na: y\nb: x\n---\n", "Lines that would read otherwise are written anew.")
    }

    /// A note with `Tags` got a second list called `tags`.
    func testATemplatesPropertyIsTheNotesWithOtherCapitals() {
        let note = "---\nTags: [mine]\nStatus: done\n---\n"
        let edit = TemplateInsertion.edit(inserting: "---\ntags: [lecture]\nstatus: todo\n---\n", into: note, at: NSRange(location: 0, length: 0))
        XCTAssertEqual(applying(edit, to: note), "---\nTags:\n  - mine\n  - lecture\nStatus: done\n---\n")
    }

    /// A heading between two dividers reads as a YAML comment: the template lost its heading in the note.
    func testATemplateThatStartsWithADividerKeepsItsHeading() {
        let template = "---\n## Summary\n---\nText\n"
        for note in ["Intro\n", "---\na: 1\n---\nIntro\n", ""] {
            let edit = TemplateInsertion.edit(inserting: template, into: note, at: NSRange(location: (note as NSString).length, length: 0))
            XCTAssertEqual(applying(edit, to: note), note + template)
            XCTAssertEqual(TemplateInsertion.propertiesLeftOut(inserting: template, into: note), [])
        }
        let emptyProperties = TemplateInsertion.edit(inserting: "---\n---\nText\n", into: "Intro\n", at: NSRange(location: 6, length: 0))
        XCTAssertEqual(emptyProperties.replacement, "Text\n", "Empty properties hold nothing to keep.")
    }

    /// A note made from a template on a phone opened scrolled to the cursor at the template's end, Properties under the top
    /// bar (second persona review, 2026-12-11): the cursor goes to the start of the text, past the properties.
    func testANoteMadeFromATemplateHasItsCursorAtTheStartOfItsText() {
        let edit = TemplateInsertion.edit(inserting: "---\ntype: recipe\n---\n# Pancakes\n## Steps\n1. \n", into: "", at: NSRange(location: 0, length: 0))
        let placed = TemplateInsertion.placingCursorAtTextStart(edit, in: "")
        XCTAssertEqual(placed.range, edit.range)
        XCTAssertEqual(placed.replacement, edit.replacement)
        let text = (("" as NSString).replacingCharacters(in: edit.range, with: edit.replacement)) as NSString
        XCTAssertEqual(text.substring(from: placed.selectionAfter.location), "# Pancakes\n## Steps\n1. \n")
        XCTAssertEqual(placed.selectionAfter.length, 0)
        let plain = TemplateInsertion.placingCursorAtTextStart(TemplateInsertion.edit(inserting: "Notes\n", into: "", at: NSRange(location: 0, length: 0)), in: "")
        XCTAssertEqual(plain.selectionAfter, NSRange(location: 0, length: 0), "Without properties the text starts the note.")
    }
}
