/**
 * File: MarkdownEditingDamageTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Editing commands that changed text they were not asked to change (the bug hunt of 2026-12-21).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MarkdownEditingDamageTests: XCTestCase {
    private func applying(_ edit: MarkdownTextEdit?, to text: String) -> String {
        guard let edit else { return text }
        let result = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertLessThanOrEqual(NSMaxRange(edit.selectionAfter), (result as NSString).length, "The selection stays inside the text.")
        return result
    }

    private func cursor(before fragment: String, in text: String) -> NSRange {
        NSRange(location: (text as NSString).range(of: fragment).location, length: 0)
    }

    // MARK: Highlights

    func testASecondColourRecoloursAHighlightSelectedWithItsMarkers() {
        let text = "==text== more words"
        let first = HighlightColorEditing.highlighting(in: text as NSString, selection: NSRange(location: 0, length: 8), color: .red)
        let red = applying(first, to: text)
        XCTAssertEqual(red, "==🔴text== more words")
        XCTAssertEqual((red as NSString).substring(with: first.selectionAfter), "text")
        let second = HighlightColorEditing.highlighting(in: red as NSString, selection: first.selectionAfter, color: .blue)
        XCTAssertEqual(applying(second, to: red), "==🔵text== more words")
        let alone = HighlightColorEditing.highlighting(in: "==text==", selection: NSRange(location: 0, length: 8), color: .red)
        XCTAssertEqual(applying(alone, to: "==text=="), "==🔴text==", "Select All keeps the selection inside the note.")
    }

    // MARK: Numbered lists

    private func returnTyped(before fragment: String, in text: String) -> String {
        let range = cursor(before: fragment, in: text)
        let plain = (text as NSString).replacingCharacters(in: range, with: "\n")
        guard let edit = MarkdownEditing.renumberingLists(replacing: range, with: "\n", in: text as NSString, tabSize: 4) else { return plain }
        return applying(edit, to: text)
    }

    func testReturnInACodeBlockLeavesItsNumbers() {
        XCTAssertEqual(returnTyped(before: "\n3. three", in: "```\n1. one\n3. three\n```"), "```\n1. one\n\n3. three\n```")
        XCTAssertEqual(returnTyped(before: "\n5. b", in: "---\nsteps: |\n  1. a\n5. b\n---\n"), "---\nsteps: |\n  1. a\n\n5. b\n---\n")
    }

    func testReturnAboveAListLeavesItsNumbers() {
        XCTAssertEqual(returnTyped(before: "\n\n3. Carol", in: "Top three:\n\n3. Carol\n2. Bob\n1. Alice"), "Top three:\n\n\n3. Carol\n2. Bob\n1. Alice")
        XCTAssertEqual(returnTyped(before: "\n1. a", in: "Exercises\n1. a\n4. b\n9. c"), "Exercises\n\n1. a\n4. b\n9. c")
    }

    func testAPastedListOfItsOwnKeepsItsNumbers() {
        let countdown = "3. Carol\n2. Bob\n1. Alice"
        XCTAssertNil(MarkdownEditing.renumberingLists(replacing: NSRange(location: 0, length: 0), with: countdown, in: "", tabSize: 4))
        XCTAssertNil(MarkdownEditing.renumberingLists(replacing: NSRange(location: 7, length: 0), with: countdown, in: "Intro\n\n\n\nOutro", tabSize: 4))
    }

    func testNumberedListCountsNestedItemsFromOne() {
        let nested = "- a\n\t- b\n\t- c\n- d\n\t- e"
        let numbered = MarkdownEditing.togglingList(numbered: true, in: nested as NSString, selection: NSRange(location: 0, length: (nested as NSString).length))
        XCTAssertEqual(applying(numbered, to: nested), "1. a\n\t1. b\n\t2. c\n2. d\n\t1. e")
    }

    // MARK: Inline markup

    func testCodeMathAndCommentComeOffThePhraseTheCursorIsIn() {
        for (marker, text, fragment, expected) in [("`", "run `git status` now", "status", "run git status now"), ("$", "$a + b$", "b", "a + b"),
                                                   ("%%", "%% hide this %%", "this", " hide this ")] {
            let edit = MarkdownEditing.togglingWrap(marker, in: text as NSString, selection: cursor(before: fragment, in: text))
            XCTAssertEqual(applying(edit, to: text), expected, marker)
        }
    }

    func testSpacesAtTheEndsOfASelectionStayOutsideTheMarkers() {
        let text = "say hello there"
        for marker in ["**", "*", "~~", "==", "`", "$"] {
            let edit = MarkdownEditing.togglingWrap(marker, in: text as NSString, selection: NSRange(location: 4, length: 6))
            XCTAssertEqual(applying(edit, to: text), "say \(marker)hello\(marker) there")
            XCTAssertEqual(edit.selectionAfter, NSRange(location: 4 + marker.utf16.count, length: 5))
        }
        let bold = "say **hello** there"
        XCTAssertEqual(applying(MarkdownEditing.togglingWrap("**", in: bold as NSString, selection: NSRange(location: 3, length: 11)), to: bold), text,
                       "A bold word selected with its spaces has the markup.")
        XCTAssertEqual(applying(MarkdownEditing.togglingWrap("%%", in: text as NSString, selection: NSRange(location: 4, length: 6)), to: text),
                       "say %%hello %%there", "A comment may hold spaces.")
    }

    func testATypographicApostropheStaysInsideItsWord() {
        let text = "I think it’s ‘fine’"
        XCTAssertEqual(applying(MarkdownEditing.togglingWrap("**", in: text as NSString, selection: cursor(before: "t’s", in: text)), to: text), "I think **it’s** ‘fine’")
        XCTAssertEqual(applying(MarkdownEditing.togglingWrap("**", in: text as NSString, selection: cursor(before: "ine", in: text)), to: text), "I think it’s ‘**fine**’")
    }

    func testBoldOverSeveralLinesWrapsEachLinesText() {
        let list = "- a\n- b\n\nLast"
        let all = NSRange(location: 0, length: (list as NSString).length)
        let bold = MarkdownEditing.togglingWrap("**", in: list as NSString, selection: all)
        let boldList = applying(bold, to: list)
        XCTAssertEqual(boldList, "- **a**\n- **b**\n\n**Last**")
        XCTAssertEqual(applying(MarkdownEditing.togglingWrap("**", in: boldList as NSString, selection: bold.selectionAfter), to: boldList), list,
                       "The same command takes it off again.")
        let tasks = "1. [ ] one\n> quoted\n# Title"
        XCTAssertEqual(applying(MarkdownEditing.togglingWrap("*", in: tasks as NSString, selection: NSRange(location: 0, length: (tasks as NSString).length)), to: tasks),
                       "1. [ ] *one*\n> *quoted*\n# *Title*")
    }

    // MARK: Pasted addresses

    func testAnAddressPastedOverAPropertysValueOrCodeStaysAnAddress() {
        let note = "---\nsource: todo\n---\nSee `here` or there\n\n```\nurl\n```\n"
        for fragment in ["todo", "here", "url"] {
            let selection = (note as NSString).range(of: fragment)
            XCTAssertNil(MarkdownEditing.linkingSelection(to: "https://a.com", in: note as NSString, selection: selection), fragment)
        }
        XCTAssertNotNil(MarkdownEditing.linkingSelection(to: "https://a.com", in: note as NSString, selection: (note as NSString).range(of: "there")))
    }

    // MARK: Tables

    func testARowTypedUnderATableJoinsIt() {
        let table = "| A | B |\n| - | - |\n"
        XCTAssertNil(MarkdownEditing.editBesideTable(typed: "|", replacing: NSRange(location: 20, length: 0), in: table as NSString))
        let code = "```\n" + table + "\n```"
        XCTAssertNil(MarkdownEditing.editBesideTable(typed: "x", replacing: NSRange(location: 24, length: 0), in: code as NSString), "In a code block nothing is a table.")
    }

    // MARK: Windows line breaks

    func testATemplateTakesTheLineBreaksOfTheNoteItGoesInto() {
        let windowsTemplate = "---\r\ntags: [x]\r\n---\r\n## Steps\r\n1. \r\n"
        let end = NSRange(location: 6, length: 0)
        XCTAssertEqual(applying(TemplateInsertion.edit(inserting: windowsTemplate, into: "Intro\n", at: end), to: "Intro\n"),
                       "---\ntags:\n  - x\n---\nIntro\n## Steps\n1. \n")
        XCTAssertEqual(applying(TemplateInsertion.edit(inserting: "## Steps\n1. \n", into: "Intro\r\n", at: NSRange(location: 7, length: 0)), to: "Intro\r\n"),
                       "Intro\r\n## Steps\r\n1. \r\n")
        XCTAssertEqual(applying(TemplateInsertion.edit(inserting: "a\r\nb\r\n", into: "", at: NSRange(location: 0, length: 0)), to: ""), "a\r\nb\r\n",
                       "A note made from a template is written as the template is.")
        XCTAssertEqual(applying(TemplateInsertion.edit(inserting: windowsTemplate, into: "", at: NSRange(location: 0, length: 0)), to: ""),
                       "---\r\ntags:\r\n  - x\r\n---\r\n## Steps\r\n1. \r\n", "Its properties too.")
    }

    func testTextAddedToAWindowsNoteKeepsItsLineBreaks() {
        XCTAssertEqual(DailyNoteCapture.text(appending: "- b\n  more", to: "# Day\r\n- a\r\n"), "# Day\r\n- a\r\n- b\r\n  more\r\n")
        XCTAssertEqual(DailyNoteCapture.text(appending: "- b", to: "# Day\r\n- a"), "# Day\r\n- a\r\n- b\r\n")
        let note = "One.\r\nTwo.\r\n"
        let first = applying(MarkdownEditing.insertingFootnote(in: note as NSString, selection: NSRange(location: 4, length: 0)), to: note)
        XCTAssertEqual(first, "One.[^1]\r\nTwo.\r\n\r\n[^1]: ")
        let second = applying(MarkdownEditing.insertingFootnote(in: first as NSString, selection: NSRange(location: 14, length: 0)), to: first)
        XCTAssertEqual(second, "One.[^1]\r\nTwo.[^2]\r\n\r\n[^1]: \r\n[^2]: ", "Beside the definition already last.")
        func inserted(_ text: String, at location: Int) -> String {
            applying(BlockInsertion.edit(inserting: "- A\n", into: text, at: NSRange(location: location, length: 0)), to: text)
        }
        XCTAssertEqual(inserted("abc\r\ndef", at: 3), "abc\r\n- A\r\ndef")
        XCTAssertEqual(inserted("abc\r\n\r\ndef", at: 5), "abc\r\n- A\r\ndef")
        XCTAssertEqual(CalendarTemplateVariable.filled("# Day\r\n{{events}}\r\nEnd", eventList: "- A\n- B\n"), "# Day\r\n- A\r\n- B\r\nEnd")
    }

    // MARK: Templates

    func testATemplatesPropertiesLeaveTheNotesOwnAsWritten() {
        let note = "---\nisbn: 0262033844 # MIT\nversion: 1.10\nid: 1234567890123456789\n---\nText"
        let edit = TemplateInsertion.edit(inserting: "---\ntags: [x]\n---\nBody", into: note, at: NSRange(location: (note as NSString).length, length: 0))
        let result = applying(edit, to: note)
        XCTAssertTrue(result.hasPrefix("---\nisbn: 0262033844 # MIT\nversion: 1.10\nid: 1234567890123456789\ntags:"), result)
        XCTAssertTrue(result.hasSuffix("---\nTextBody"), result)
        XCTAssertEqual(edit.selectionAfter, NSRange(location: (result as NSString).length, length: 0))
    }

    // MARK: Links

    func testALinksTargetIsReadWithoutTheSpacesAroundIt() {
        XCTAssertEqual(WikiLinkResolver.targetAndLabel(of: "Fourier transform | FT").target, "Fourier transform")
        guard case .note(let target, _)? = LinkLocator.link(in: "See [[Fourier transform | FT]].", at: 8, includesEnd: true) else { return XCTFail("No link found.") }
        XCTAssertEqual(target, "Fourier transform")
        guard case .note(let tableTarget, _)? = LinkLocator.link(in: "| a | [[Note\\|x]] |", at: 9, includesEnd: true) else { return XCTFail("No link found in the table row.") }
        XCTAssertEqual(tableTarget, "Note", "The backslash before a table's pipe is not part of the name.")
    }
}
