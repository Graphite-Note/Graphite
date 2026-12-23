/**
 * File: MacTextSubstitutionsTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The Mac's automatic text changes are off in a note until chosen in its menus, the choice is kept, and code and
 *              markup stay as typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI

@MainActor
final class MacTextSubstitutionsTests: XCTestCase {
    private func noteTextView() throws -> MarkdownMacTextView {
        try XCTUnwrap(MarkdownMacTextView.makeScrollableTextView().documentView as? MarkdownMacTextView)
    }

    func testANoteStartsWithEveryAutomaticChangeOff() throws {
        let textView = try noteTextView()
        textView.isAutomaticSpellingCorrectionEnabled = true
        textView.isAutomaticTextReplacementEnabled = true
        textView.smartInsertDeleteEnabled = true
        MacTextSubstitutions().apply(to: textView)
        XCTAssertEqual(MacTextSubstitutions(of: textView), [])
        XCTAssertFalse(textView.isAutomaticSpellingCorrectionEnabled)
        XCTAssertFalse(textView.isAutomaticTextReplacementEnabled)
        XCTAssertFalse(textView.smartInsertDeleteEnabled)
    }

    func testAChoiceInTheEditMenuIsReportedAndAppliedToAnotherNote() throws {
        let textView = try noteTextView()
        MacTextSubstitutions().apply(to: textView)
        var chosen = MacTextSubstitutions()
        textView.substitutionsWereChosen = { choice in chosen = choice }
        textView.toggleAutomaticSpellingCorrection(nil)
        textView.toggleAutomaticQuoteSubstitution(nil)
        XCTAssertEqual(chosen, [.spellingCorrection, .smartQuotes])

        let otherNote = try noteTextView()
        chosen.apply(to: otherNote)
        XCTAssertTrue(otherNote.isAutomaticSpellingCorrectionEnabled)
        XCTAssertTrue(otherNote.isAutomaticQuoteSubstitutionEnabled)
        XCTAssertFalse(otherNote.isAutomaticDashSubstitutionEnabled)
        textView.toggleAutomaticSpellingCorrection(nil)
        XCTAssertEqual(chosen, .smartQuotes)
    }

    /// Edit > Substitutions > Show Substitutions: the panel's boxes set the text view's switches and send it no menu action.
    func testAChoiceInTheSubstitutionsPanelIsReportedAndOneThatIsAppliedIsNot() throws {
        let textView = try noteTextView()
        MacTextSubstitutions().apply(to: textView)
        var choices: [MacTextSubstitutions] = []
        textView.substitutionsWereChosen = { choice in choices.append(choice) }
        textView.isAutomaticDashSubstitutionEnabled = true
        textView.isAutomaticTextReplacementEnabled = true
        XCTAssertEqual(choices, [.smartDashes, [.smartDashes, .textReplacement]])
        MacTextSubstitutions.smartQuotes.apply(to: textView)
        XCTAssertEqual(MacTextSubstitutions(of: textView), .smartQuotes)
        XCTAssertEqual(choices.count, 2)
        textView.toggleAutomaticQuoteSubstitution(nil)
        XCTAssertEqual(choices.last, [])
    }

    /// Smart Dashes made `—` of the line under a table's header and of the lines around the properties, and Smart Quotes
    /// changed the quotes of code.
    func testSubstitutionsLeaveCodeLinksPropertiesAndLinesOfDashesAsTyped() async throws {
        let text = """
        ---
        title: "x"
        ---
        Say "yes" -- now
        | a |
        | --- |
        Run `echo "b" -- c` and `ls "d
        See [[Tom's "note"]] and "more"
        A [site](http://x.y/a--b and <img alt="c"> with 3 < 4 -- so
        <!-- hidden -->
        ```swift
        let name = "e"
        ```
        """
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        let source = text as NSString
        /// What is left to change of `typed`, found after `place`, when the paragraph it stands in is checked.
        func isChanged(_ typed: String, after place: String) -> Bool {
            let start = NSMaxRange(source.range(of: place))
            let range = source.range(of: typed, range: NSRange(location: start, length: source.length - start))
            let paragraph = source.paragraphRange(for: range)
            let result = NSTextCheckingResult.replacementCheckingResult(range: NSRange(location: range.location - paragraph.location, length: range.length),
                                                                        replacementString: "—")
            return !fixture.coordinator.textView(fixture.textView, didCheckTextIn: paragraph, types: 0, options: [:], results: [result],
                                                 orthography: NSOrthography(dominantScript: "Latn", languageMap: ["Latn": ["en"]]), wordCount: 1).isEmpty
        }
        XCTAssertTrue(isChanged("\"", after: "Say "))
        XCTAssertTrue(isChanged("--", after: "Say "))
        XCTAssertTrue(isChanged("\"", after: "]] and "))
        XCTAssertFalse(isChanged("\"", after: "title: "), "Properties")
        XCTAssertFalse(isChanged("---", after: "title: \"x\"\n"), "The end of the properties")
        XCTAssertFalse(isChanged("---", after: "| a |"), "A table")
        XCTAssertFalse(isChanged("--", after: "echo"), "Code")
        XCTAssertFalse(isChanged("\"", after: "`ls "), "Code whose closing backtick is still to come")
        XCTAssertFalse(isChanged("\"", after: "[[Tom's "), "A note's name")
        XCTAssertFalse(isChanged("\"", after: "let name = "), "A code block")
        XCTAssertFalse(isChanged("--", after: "](http"), "An address still being typed")
        XCTAssertFalse(isChanged("--", after: "<!"), "An HTML comment")
        XCTAssertFalse(isChanged("--", after: "hidden"), "An HTML comment's end")
    }
}
#endif
