/**
 * File: WrappedLineIndentationMacTests.swift
 * ------------------------------------------
 * Layer: Tests (Graphite UI)
 * Description: The lines a long list item or quote wraps onto start under its text in the Mac editor, at every depth, from
 *              the right too, and as the marker changes, shows or hides.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI

@MainActor
final class WrappedLineIndentationMacTests: XCTestCase {
    private static let words = "words that go on until the line is full and has to wrap onto the next one, which starts under these words"
    private static let rightToLeftWords = "كلمات تستمر حتى يمتلئ السطر كله ثم ينتقل الباقي إلى السطر التالي الذي يبدأ تحت هذه الكلمات"

    private var fixtures: [MacMarkdownEditorFixture] = []

    override func tearDown() async throws {
        for fixture in fixtures { fixture.tearDown() }
        fixtures = []
        try await super.tearDown()
    }

    /// An editor showing `note` with the caret at its start.
    private func makeEditor(showing note: String, width: CGFloat = 600) async throws -> MacMarkdownEditorFixture {
        let fixture = try await MacMarkdownEditorFixture(text: note)
        fixtures.append(fixture)
        resize(fixture, to: width)
        return fixture
    }

    private func resize(_ fixture: MacMarkdownEditorFixture, to width: CGFloat) {
        fixture.textView.frame.size.width = width
        fixture.textView.layoutSubtreeIfNeeded()
    }

    /// The paragraph of the line starting with `start`, laid out.
    private func paragraph(startingWith start: String, in fixture: MacMarkdownEditorFixture) throws -> NSTextLayoutFragment {
        let source = fixture.textView.string as NSString
        let found = source.range(of: start)
        XCTAssertNotEqual(found.location, NSNotFound, start)
        let textLayoutManager = try XCTUnwrap(fixture.textView.textLayoutManager)
        let documentStart = textLayoutManager.documentRange.location
        let location = try XCTUnwrap(textLayoutManager.location(documentStart, offsetBy: source.lineRange(for: found).location))
        var paragraph: NSTextLayoutFragment?
        textLayoutManager.enumerateTextLayoutFragments(from: location, options: [.ensuresLayout]) { fragment in
            paragraph = fragment
            return false
        }
        return try XCTUnwrap(paragraph)
    }

    /// Where the text after `marker` starts on the paragraph's first line, and where each of its other lines starts.
    private func starts(ofLineStartingWith marker: String, followedBy text: String = "",
                        in fixture: MacMarkdownEditorFixture) throws -> (text: CGFloat, wrappedLines: [CGFloat]) {
        let lines = try paragraph(startingWith: marker + text, in: fixture).textLineFragments
        let firstLine = try XCTUnwrap(lines.first)
        let textStart = firstLine.typographicBounds.minX + firstLine.locationForCharacter(at: (marker as NSString).length).x
        return (textStart, lines.dropFirst().map(\.typographicBounds.minX))
    }

    private func assertWrappedLinesStartUnderTheText(ofLineStartingWith marker: String, in fixture: MacMarkdownEditorFixture,
                                                     _ message: String = "", line: UInt = #line) throws {
        let starts = try starts(ofLineStartingWith: marker, in: fixture)
        XCTAssertFalse(starts.wrappedLines.isEmpty, "\(marker.debugDescription) wraps. \(message)", line: line)
        for wrappedLine in starts.wrappedLines {
            XCTAssertEqual(wrappedLine, starts.text, accuracy: 0.6, "\(marker.debugDescription) \(message)", line: line)
        }
    }

    /// They started at the note's left margin, left of the bullet, so the items of a list ran into each other.
    func testAnItemsWrappedLinesStartUnderItsTextAtEveryDepth() async throws {
        let markers = ["- ", "* ", "\t- ", "\t\t- ", "    - ", "7. ", "12. ", "\t3) ", "- [ ] ", "\t- [ ] ", "8. [ ] ", "> - ", "> 9. ", "> \t+ ", "> > - "]
        for marker in markers {
            let fixture = try await makeEditor(showing: "Above\n\n\(marker)\(Self.words)\n\nBelow\n")
            try assertWrappedLinesStartUnderTheText(ofLineStartingWith: marker, in: fixture)
            XCTAssertGreaterThan(try starts(ofLineStartingWith: marker, in: fixture).text, 5, marker)
        }
        let plain = try await makeEditor(showing: "Above\n\n\(Self.words)\n")
        XCTAssertEqual(Set(try starts(ofLineStartingWith: "words", in: plain).wrappedLines), [0], "A paragraph keeps the margin")
    }

    func testACalloutsWrappedLinesStartUnderItsText() async throws {
        let fixture = try await makeEditor(showing: "Above\n\n> [!note] Title\n> - \(Self.words)\n> \(Self.words) again\n\nBelow\n")
        fixture.textView.setSelectedRange((fixture.textView.string as NSString).range(of: "Title"))
        try assertWrappedLinesStartUnderTheText(ofLineStartingWith: "> - ", in: fixture)
        let quoted = try starts(ofLineStartingWith: "> ", followedBy: "words", in: fixture)
        XCTAssertFalse(quoted.wrappedLines.isEmpty)
        for wrappedLine in quoted.wrappedLines { XCTAssertEqual(wrappedLine, quoted.text, accuracy: 0.6) }
    }

    func testARightToLeftItemsWrappedLinesEndUnderItsText() async throws {
        for marker in ["- ", "\t- ", "3. ", "> - "] {
            let fixture = try await makeEditor(showing: "Above\n\n\(marker)\(Self.rightToLeftWords)\n\nBelow\n", width: 420)
            let paragraph = try paragraph(startingWith: marker + "ك", in: fixture)
            let lines = paragraph.textLineFragments.filter { line in line.characterRange.length > 0 }
            XCTAssertGreaterThan(lines.count, 1, marker)
            let firstLine = try XCTUnwrap(lines.first)
            // A character's place from the right is its right side.
            let textEnd = firstLine.typographicBounds.minX + firstLine.locationForCharacter(at: (marker as NSString).length).x
            for wrappedLine in lines.dropFirst() {
                XCTAssertEqual(wrappedLine.typographicBounds.maxX, textEnd, accuracy: 0.6, marker.debugDescription)
            }
            XCTAssertLessThan(textEnd, firstLine.typographicBounds.maxX - 5, "The marker is right of the text, \(marker.debugDescription)")
        }
    }

    func testTheCaretEnteringAnItemMovesNoneOfItsLines() async throws {
        for marker in ["- ", "\t- ", "12. ", "> ", "> - "] {
            let fixture = try await makeEditor(showing: "Above\n\n\(marker)\(Self.words)\n\nBelow\n")
            let away = try starts(ofLineStartingWith: marker, in: fixture)
            fixture.textView.setSelectedRange((fixture.textView.string as NSString).range(of: "full"))
            let inside = try starts(ofLineStartingWith: marker, in: fixture)
            XCTAssertEqual(inside.text, away.text, accuracy: 0.01, marker.debugDescription)
            XCTAssertEqual(inside.wrappedLines, away.wrappedLines, marker.debugDescription)
            fixture.textView.setSelectedRange(NSRange(location: 0, length: 0))
            XCTAssertEqual(try starts(ofLineStartingWith: marker, in: fixture).wrappedLines, away.wrappedLines, marker.debugDescription)
        }
    }

    /// With the caret on a task its `- ` shows left of the checkbox, which moves its first line: the others go with it.
    func testATasksWrappedLinesFollowItsTextAsItsMarkerShowsAndHides() async throws {
        let fixture = try await makeEditor(showing: "Above\n\n- [ ] \(Self.words)\n\nBelow\n")
        try assertWrappedLinesStartUnderTheText(ofLineStartingWith: "- [ ] ", in: fixture, "The caret is elsewhere")
        fixture.textView.setSelectedRange((fixture.textView.string as NSString).range(of: "full"))
        try assertWrappedLinesStartUnderTheText(ofLineStartingWith: "- [ ] ", in: fixture, "The caret is on the task")
        fixture.textView.setSelectedRange(NSRange(location: 0, length: 0))
        try assertWrappedLinesStartUnderTheText(ofLineStartingWith: "- [ ] ", in: fixture, "The caret left the task")
    }

    func testIndentingAndRenumberingAnItemMovesItsWrappedLinesWithItsText() async throws {
        let fixture = try await makeEditor(showing: "Above\n\n9. \(Self.words)\n\nBelow\n")
        let textView = fixture.textView
        let itemStart = (textView.string as NSString).range(of: "9.").location
        textView.insertText("9", replacementRange: NSRange(location: itemStart, length: 0))
        try assertWrappedLinesStartUnderTheText(ofLineStartingWith: "99. ", in: fixture)
        textView.insertText("\t", replacementRange: NSRange(location: itemStart, length: 0))
        try assertWrappedLinesStartUnderTheText(ofLineStartingWith: "\t99. ", in: fixture)
        XCTAssertGreaterThan(try starts(ofLineStartingWith: "\t99. ", in: fixture).text, MarkdownTextStyler.tabInterval)
        textView.insertText("", replacementRange: NSRange(location: itemStart, length: ("\t99. " as NSString).length))
        XCTAssertEqual(Set(try starts(ofLineStartingWith: "words", in: fixture).wrappedLines), [0], "Text without a marker is at the margin")
    }

    /// Indented past the end of a narrow column, the wrapped lines of a deep item had no width, and their words were not drawn.
    func testADeepItemKeepsRoomForItsWordsInANarrowColumn() async throws {
        let marker = String(repeating: "\t", count: 9) + "- "
        let fixture = try await makeEditor(showing: "Above\n\n\(marker)\(Self.words)\n\nBelow\n", width: 900)
        try assertWrappedLinesStartUnderTheText(ofLineStartingWith: marker, in: fixture, "In a wide column")
        resize(fixture, to: 360)
        let lines = try paragraph(startingWith: marker, in: fixture).textLineFragments
        XCTAssertGreaterThan(lines.count, 3)
        for line in lines.dropFirst().dropLast() { XCTAssertGreaterThan(line.typographicBounds.width, 60, "Each line holds words") }
        resize(fixture, to: 900)
        try assertWrappedLinesStartUnderTheText(ofLineStartingWith: marker, in: fixture, "In the wide column again")
    }

    /// In a vault set to "Right-to-left" what has no letter starts at the right: numbers, an empty line and the caret in it.
    /// Text with letters keeps the side of its first letter, and code runs from the left.
    func testLinesWithoutLettersStartOnTheVaultsSide() async throws {
        let note = "Above\n\n123 + 456\n\n- 2026\n\nEnglish\n\n```\n}\n```\n"
        let fixture = try await makeEditor(showing: note)
        let source = note as NSString
        func start(ofLineStartingWith line: String) throws -> CGFloat {
            let paragraph = try paragraph(startingWith: line, in: fixture)
            let firstLine = try XCTUnwrap(paragraph.textLineFragments.first)
            return paragraph.layoutFragmentFrame.minX + firstLine.typographicBounds.minX + firstLine.locationForCharacter(at: 0).x
        }
        for line in ["123", "- 2026", "English", "```\n}", "}"] { XCTAssertLessThan(try start(ofLineStartingWith: line), 40, line) }
        for mode in [EditingMode.livePreview, .source] {
            var configuration = fixture.coordinator.styling.configuration
            configuration.runsFromRightToLeft = true
            configuration.mode = mode
            fixture.coordinator.styling.configuration = configuration
            fixture.coordinator.restyleEverything(in: fixture.textView)
            for line in ["123", "- 2026"] { XCTAssertGreaterThan(try start(ofLineStartingWith: line), 500, "\(line) \(mode)") }
            for line in ["English", "```\n}", "}"] { XCTAssertLessThan(try start(ofLineStartingWith: line), 40, "\(line) \(mode)") }
            for (place, location) in [("an empty line", source.range(of: "\n\n123").location + 1), ("the empty last line", source.length)] {
                fixture.textView.setSelectedRange(NSRange(location: location, length: 0))
                let caret = fixture.window.convertFromScreen(fixture.textView.firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: nil))
                XCTAssertGreaterThan(fixture.textView.convert(caret, from: nil).minX, 500, "The caret in \(place) \(mode)")
            }
        }
    }

    func testATitleWithoutLettersStandsOnTheVaultsSide() async throws {
        let fixture = try await makeEditor(showing: "Text\n")
        func alignment(ofTitle title: String, inRightToLeftVault isRightToLeft: Bool) throws -> NSTextAlignment {
            fixture.textView.runsFromRightToLeft = isRightToLeft
            fixture.textView.inlineTitle = (title, .boldSystemFont(ofSize: 26), .labelColor)
            return try XCTUnwrap(fixture.textView.inlineTitleLabel).alignment
        }
        XCTAssertEqual(try alignment(ofTitle: "2026-12-23", inRightToLeftVault: true), .right)
        XCTAssertEqual(try alignment(ofTitle: "Lecture", inRightToLeftVault: true), .natural)
        XCTAssertEqual(try alignment(ofTitle: "2026-12-23", inRightToLeftVault: false), .natural)
    }

    /// The indent is the layout's: nothing of it is in the note's text, which copying and undo take their attributes from.
    func testTheIndentIsNotKeptInTheNotesText() async throws {
        let fixture = try await makeEditor(showing: "Above\n\n- \(Self.words)\n")
        let textStorage = try XCTUnwrap(fixture.textView.textStorage)
        let item = (textStorage.string as NSString).range(of: "- ").location
        XCTAssertEqual((textStorage.attribute(.paragraphStyle, at: item, effectiveRange: nil) as? NSParagraphStyle)?.headIndent, 0)
    }

    func testTheCharactersBeforeALinesText() {
        let lengths: [(line: String, length: Int)] = [
            ("Plain", 0), ("- item", 2), ("-item", 0), ("-", 0), ("**Bold** text", 0), ("* item", 2), ("+\titem", 2), ("1. item", 3), ("10) item", 4),
            ("2026 was", 0), ("1.5 m", 0), ("\t\t- item", 4), ("  text", 2), ("> quote", 2), (">quote", 1), ("> > - [x] task", 10), ("- [ ] task", 6),
            ("- [ ]", 2), ("- [link](a.md)", 2), ("- - item", 4), ("[ ] text", 0), ("---", 0), ("", 0), ("- ", 2),
        ]
        for (line, length) in lengths {
            let text = "Before\n\(line)" as NSString
            let lineRange = NSRange(location: 7, length: (line as NSString).length)
            XCTAssertEqual(WrappedLineIndentation.prefixLength(ofLine: lineRange, in: text), length, line.debugDescription)
        }
    }
}
#endif
