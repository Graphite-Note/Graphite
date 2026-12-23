/**
 * File: MarkdownEditingCutMarkupTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Bold, highlight and the like over a selection that begins or ends inside a phrase in that markup, or takes in
 *              the marker its line begins with.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MarkdownEditingCutMarkupTests: XCTestCase {
    /// A note's line with its selection between « and ».
    private func line(_ marked: String) -> (text: String, selection: NSRange) {
        let start = (marked as NSString).range(of: "«").location
        let end = (marked as NSString).range(of: "»").location - 1
        let text = marked.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
        return (text, NSRange(location: start, length: end - start))
    }

    /// The line after `edit`, with what is selected then between « and ».
    private func result(of edit: MarkdownTextEdit, in text: String) -> String {
        let written = NSMutableString(string: (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement))
        written.insert("»", at: NSMaxRange(edit.selectionAfter))
        written.insert("«", at: edit.selectionAfter.location)
        return written as String
    }

    private func toggling(_ marker: String, _ marked: String) -> String {
        let (text, selection) = line(marked)
        return result(of: MarkdownEditing.togglingWrap(marker, in: text as NSString, selection: selection), in: text)
    }

    /// `**one two** three` with "two three" made bold was written `**one **two three**`, whose asterisks showed.
    func testAPhraseTheSelectionCutsJoinsIt() {
        XCTAssertEqual(toggling("**", "**one «two** three»"), "**«one two three»**")
        XCTAssertEqual(toggling("**", "«one **two» three** four"), "**«one two three»** four")
        XCTAssertEqual(toggling("**", "**one «two** and **three» four**"), "**«one two and three four»**")
        XCTAssertEqual(toggling("*", "*one «two* three»"), "*«one two three»*")
        XCTAssertEqual(toggling("~~", "~~one «two~~ three»"), "~~«one two three»~~")
        XCTAssertEqual(toggling("==", "==one «two== three»"), "==«one two three»==")
    }

    /// `***one two***` was left as it was cut, and the asterisks written inside it showed. The other style stays on its words.
    func testBoldItalicTheSelectionCutsIsExtendedInTheStyleAskedFor() {
        XCTAssertEqual(toggling("**", "***one «two*** three»"), "**«*one two* three»**")
        XCTAssertEqual(toggling("*", "***one «two*** three»"), "*«**one two** three»*")
        XCTAssertEqual(toggling("**", "«one ***two» three***"), "**«one *two three*»**")
        XCTAssertEqual(toggling("*", "«one ***two» three***"), "*«one **two three**»*")
        XCTAssertEqual(toggling("**", "***one «two*** and **three» four**"), "**«*one two* and three four»**")
        XCTAssertEqual(toggling("**", "**«*one two* three»**"), "«*one two* three»", "Pressed again, only the bold goes.")
    }

    /// What is written has each style where it is meant.
    func testBoldItalicExtendedReadsAsBoldAndItalicWhereMeant() {
        let text = "***one two* three**" as NSString
        let spans = MarkdownStyleScanner.spans(in: text, range: NSRange(location: 0, length: text.length))
        func phrase(_ style: MarkdownStyle) -> String? {
            spans.first { span in span.style == style }?.inlineElementRange.map { range in text.substring(with: range) }
        }
        XCTAssertEqual(phrase(.strong), "***one two* three**")
        XCTAssertEqual(phrase(.emphasis), "*one two*")
    }

    /// Taken out as a whole, the outer phrase was measured with the inner one's markers, already gone.
    func testAPhraseInsideAnotherInTheSameMarkupJoinsTheOneMade() {
        XCTAssertEqual(toggling("**", "**one **two** thr«ee** four»"), "**«one two three four»**")
        XCTAssertEqual(toggling("*", "«one *two» **three** four*"), "*«one two **three** four»*")
    }

    func testAnExtendedHighlightKeepsItsColourUnlessAnotherIsChosen() {
        XCTAssertEqual(toggling("==", "==🔴one «two== three»"), "==🔴«one two three»==")
        let (text, selection) = line("==🔴one «two== three»")
        let edit = HighlightColorEditing.highlighting(in: text as NSString, selection: selection, color: .green)
        XCTAssertEqual(result(of: edit, in: text), "==🟢«one two three»==")
    }

    func testAPhraseInOtherMarkupIsLeftAlone() {
        XCTAssertEqual(toggling("~~", "**one** «two»"), "**one** ~~«two»~~")
        XCTAssertEqual(toggling("**", "**one** «two»"), "**one** **«two»**")
        XCTAssertEqual(toggling("*", "**one** «two»"), "**one** *«two»*")
    }

    /// Bold over a word of a bold phrase wrote `**one **two****`, and one more pair of markers at each press.
    func testAPartOfAPhraseTakesTheMarkupOffTheWholePhrase() {
        XCTAssertEqual(toggling("**", "x **one «two»** y"), "x one «two» y")
        XCTAssertEqual(toggling("**", "**«one two» three**"), "«one two» three")
        XCTAssertEqual(toggling("**", "**one «two**» three"), "one «two» three")
        XCTAssertEqual(toggling("*", "**bold** *one «two» three*"), "**bold** one «two» three")
        XCTAssertEqual(toggling("~~", "~~one «two» three~~"), "one «two» three")
        XCTAssertEqual(toggling("`", "`one «two» three`"), "one «two» three")
        XCTAssertEqual(toggling("$", "$x + «y»$"), "x + «y»")
        XCTAssertEqual(toggling("%%", "%%one «two»%%"), "one «two»")
        XCTAssertEqual(toggling("*", "**one «two»**"), "**one *«two»***", "Italic inside bold is no part of an italic phrase.")
        XCTAssertEqual(toggling("**", "\\*\\*one «two»\\*\\*"), "\\*\\*one **«two»**\\*\\*", "Escaped asterisks are text.")
    }

    /// Bold took the asterisks out of code and formulas in the selection: `2**3` became `23`.
    func testMarkersInCodeAndFormulasInTheSelectionStay() {
        XCTAssertEqual(toggling("**", "is «`2**3` or $a**b$» x"), "is **«`2**3` or $a**b$»** x")
        XCTAssertEqual(toggling("**", "is **«`2**3`»** x"), "is «`2**3`» x")
        XCTAssertEqual(toggling("==", "«when `a == b`, **stop**»"), "==«when `a == b`, **stop**»==")
        XCTAssertEqual(toggling("**", "«**a** and `b**c`»"), "**«a and `b**c`»**")
        XCTAssertEqual(toggling("**", "«a `2**3`\nb»"), "«**a `2**3`**\n**b**»")
        XCTAssertEqual(toggling("**", "«**a `2**3`**\n**b**»"), "«a `2**3`\nb»")
    }

    /// The marker was taken from behind its backslash, `a \== b` becoming `a \ b`. Its second character gets a backslash too:
    /// with one alone the phrase ended there.
    func testAnEscapedMarkerInTheSelectionStays() {
        XCTAssertEqual(toggling("==", "«a \\== b»"), "==«a \\=\\= b»==")
        XCTAssertEqual(toggling("**", "«a \\*\\** b»"), "**«a \\*\\*\\* b»**")
        XCTAssertEqual(toggling("**", "«a \\*\\* b»"), "**«a \\*\\* b»**")
        XCTAssertEqual(toggling("~~", "«a \\~~ b\nc»"), "«~~a \\~\\~ b~~\n~~c~~»")
    }

    /// Two highlights that hold one another, on lines selected together, each took its text out by its whole length: the app
    /// stopped, or letters went.
    func testHighlightsInsideOneAnotherOverSeveralLinesKeepEveryLetter() {
        func colouring(_ marked: String) -> String {
            let (text, selection) = line(marked)
            return result(of: HighlightColorEditing.highlighting(in: text as NSString, selection: selection, color: .green), in: text)
        }
        XCTAssertEqual(colouring("«x ==a [b ==c== d](address)==\ny»"), "«==🟢x a [b ==c== d](address)==\n==🟢y==»")
        XCTAssertEqual(colouring("x [a =«=b== c](address)one==🔴red==\r\n»two"), "x «==🟢[a ==b== c](address)onered==»\r\ntwo", "The link it cuts is in it whole.")
    }

    func testPressingTheButtonTwiceGivesTheTextBack() {
        for marked in ["one «two» three", "* one «two» three", "> - [ ] «one»", "**bold** «two»", "$a*b$ «two»", "one «two * three»", "# «Title»",
                       "one «two* three» four", "«a *b» c", "see «[**a** b](address) now»", "«[[Note|a ~~b~~ c]] d»"] {
            for marker in ["**", "*", "~~", "==", "`"] {
                let (text, selection) = line(marked)
                let first = MarkdownEditing.togglingWrap(marker, in: text as NSString, selection: selection)
                let written = (text as NSString).replacingCharacters(in: first.range, with: first.replacement)
                let second = MarkdownEditing.togglingWrap(marker, in: written as NSString, selection: first.selectionAfter)
                XCTAssertEqual(result(of: second, in: written), marked, marker)
            }
        }
    }

    /// The comment the selection cuts got a second marker inside it, and what followed was no comment.
    func testACommentTheSelectionCutsJoinsIt() {
        XCTAssertEqual(toggling("%%", "%%one «two%% three»"), "%%«one two three»%%")
        XCTAssertEqual(toggling("%%", "«one %%two» three%%"), "%%«one two three»%%")
        XCTAssertEqual(toggling("%%", "%%one «two%% and %%three» four%%"), "%%«one two and three four»%%")
        XCTAssertEqual(toggling("%%", "%%«one two three»%%"), "«one two three»")
        XCTAssertEqual(toggling("%%", "%%\none\n%% two «three»"), "%%\none\n%% two %%«three»%%", "The comment above is closed before the selection.")
    }

    /// The text of a link has markup of its own, which bold around the link took out for good.
    func testMarkupInTheTextOfALinkStays() {
        XCTAssertEqual(toggling("**", "«see [a **b** c](address) and **d**»"), "**«see [a **b** c](address) and d»**")
        XCTAssertEqual(toggling("**", "**one «two** [**b**](address)»"), "**«one two [**b**](address)»**")
        XCTAssertEqual(toggling("==", "«==a [b ==c== d](address)==»"), "«a [b ==c== d](address)»")
        XCTAssertEqual(toggling("==", "«x ==a [b ==c== d](address)==»"), "==«x a [b ==c== d](address)»==")
        XCTAssertEqual(toggling("**", "see [«**a** b»](address)"), "see [**«a b»**](address)", "Within the link's text a phrase joins the one made.")
    }

    /// The markers went before the line's own, and the heading was a paragraph that began with a number sign.
    func testALineSelectedWithItsMarkerKeepsIt() {
        XCTAssertEqual(toggling("**", "«# Title»"), "# **«Title»**")
        XCTAssertEqual(toggling("==", "«- [ ] Buy milk»"), "- [ ] ==«Buy milk»==")
        XCTAssertEqual(toggling("`", "«# comment»"), "`«# comment»`", "Made code, a line is taken as written.")
        XCTAssertEqual(toggling("**", "«#tag»"), "**«#tag»**")
    }
}
