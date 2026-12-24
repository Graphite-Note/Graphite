/**
 * File: MarkdownEditingLoneMarkersTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: Bold, strikethrough, highlight and italic around text that holds their marker standing alone, and over a selection
 *              that cuts a link, code or another phrase: what shows stays, and a second press gives the text back.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import GraphiteTestSupport
import XCTest
@testable import GraphiteCore

final class MarkdownEditingLoneMarkersTests: XCTestCase {
    /// The line after the button of `marker`, with its selection between « and » before and after.
    private func toggling(_ marker: String, _ marked: String) -> String {
        let start = (marked as NSString).range(of: "«").location
        let end = (marked as NSString).range(of: "»").location - 1
        let text = marked.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "") as NSString
        let edit = MarkdownEditing.togglingWrap(marker, in: text, selection: NSRange(location: start, length: end - start))
        let written = NSMutableString(string: text.replacingCharacters(in: edit.range, with: edit.replacement))
        written.insert("»", at: NSMaxRange(edit.selectionAfter))
        written.insert("«", at: edit.selectionAfter.location)
        return written as String
    }

    /// What a line shows: its text without the markers the editor hides.
    private func shownText(_ marked: String) -> String {
        let text = marked.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "") as NSString
        let shown = NSMutableString(string: text)
        var hiddenPlaces = IndexSet()
        for span in MarkdownStyleScanner.spans(in: text, range: NSRange(location: 0, length: text.length)) where span.style == .concealableMarker {
            hiddenPlaces.insert(integersIn: span.range.location..<NSMaxRange(span.range))
        }
        for run in hiddenPlaces.rangeView.reversed() { shown.deleteCharacters(in: NSRange(location: run.lowerBound, length: run.count)) }
        return shown as String
    }

    /// `a ** b` made bold was written `**a  b**`, and the asterisks were gone for good.
    func testAMarkerThatStandsAloneStaysInTheText() {
        XCTAssertEqual(toggling("**", "«a ** b»"), "**«a ** b»**")
        XCTAssertEqual(toggling("~~", "«a ~~ b»"), "~~«a ~~ b»~~")
        XCTAssertEqual(toggling("==", "«a == b»"), "==«a == b»==")
        XCTAssertEqual(toggling("**", "is «2**3» x"), "is **«2\\*\\*3»** x", "Without the backslashes the bold would end at its second marker.")
        XCTAssertEqual(toggling("~~", "is «a~~b» x"), "is ~~«a\\~\\~b»~~ x")
        XCTAssertEqual(toggling("==", "is «a==b» x"), "is ==«a\\=\\=b»== x")
        XCTAssertEqual(toggling("*", "is «3*4» x"), "is *«3\\*4»* x")
        XCTAssertEqual(toggling("**", "«**a** and 2**3»"), "**«a and 2\\*\\*3»**", "A phrase in the selection joins the one made.")
    }

    func testASecondPressGivesTheTextBackAndEveryCharacterShows() {
        for marked in ["«a ** b»", "«a ~~ b»", "«a == b»", "is «2**3» x", "is «a~~b» x", "is «a==b» x", "is «3*4» x", "«**kwargs»", "«a ** b\n- c==d»",
                       "«`2**3` and 2**3»", "«[a==b](u) or a==b»", "«a \\*\\* b»", "«**kwargs and 3*4»", "x**2 is «big»", "«x»**2", "2**«x»", "«a» ~~ b"] {
            for marker in ["**", "~~", "==", "*"] {
                let first = toggling(marker, marked), second = toggling(marker, first)
                XCTAssertEqual(shownText(first), shownText(marked), "\(marker) on \(marked) wrote \(first)")
                XCTAssertEqual(second.filter { character in !"«»".contains(character) }, marked.filter { character in !"«»".contains(character) },
                               "\(marker) twice on \(marked), after \(first)")
            }
        }
    }

    /// Bold from the middle of a link's words to after it was written `[two **words](address) and** more`.
    func testALinkCodeAFormulaOrAPhraseTheSelectionCutsIsTakenWhole() {
        XCTAssertEqual(toggling("**", "[two «words](address) and» more"), "**«[two words](address) and»** more")
        XCTAssertEqual(toggling("==", "see «the [[Note|two» words]]"), "see ==«the [[Note|two words]]»==")
        XCTAssertEqual(toggling("~~", "`a «b` and» c"), "~~«`a b` and»~~ c")
        XCTAssertEqual(toggling("**", "$a «b$ and» c"), "**«$a b$ and»** c")
        XCTAssertEqual(toggling("**", "~~one «two~~ and» c"), "**«~~one two~~ and»** c")
        XCTAssertEqual(toggling("**", "a\n[two «words](address)\nand» more"), "a\n«**[two words](address)**\n**and**» more")
        XCTAssertEqual(toggling("**", "[two «words»](address)"), "[two **«words»**](address)", "A part of a link's words takes the markup itself.")
        XCTAssertEqual(toggling("**", "a \\«* b»"), "a **«\\* b»**", "A backslash goes with its character.")
        let color = HighlightColorEditing.highlighting(in: "[two words](address) and" as NSString, selection: NSRange(location: 5, length: 19), color: .green)
        XCTAssertEqual(color.replacement, "==🟢[two words](address) and==")
    }

    /// `**one**` right beside the selection made one run of four asterisks, which is no marker.
    func testAPhraseRightBesideTheSelectionJoinsIt() {
        XCTAssertEqual(toggling("**", "«over»**bold** x"), "**«overbold»** x")
        XCTAssertEqual(toggling("~~", "~~one~~«two»"), "~~«onetwo»~~")
    }

    /// Bold off took asterisks that are text: those beside spaces, and one after a backslash.
    func testAsterisksThatAreNoMarkersAreNotTakenOff() {
        XCTAssertEqual(shownText(toggling("*", "a «* b *» c")), "a * b * c")
        XCTAssertEqual(toggling("*", "a *«b \\»* c"), "a *«\\*b \\*»* c")
    }

    /// The lines of a formula got markers of their own, which took the formula apart, and a coloured highlight left its emoji.
    func testSeveralLinesLeaveAFormulaAloneAndTakeAColourOff() {
        XCTAssertEqual(toggling("**", "«a\n$$\nx + y\n$$\nb»"), "«**a**\n$$\nx + y\n$$\n**b**»")
        XCTAssertEqual(toggling("==", "«==🔴one==\n==two==»"), "«one\ntwo»")
        XCTAssertEqual(toggling("**", "«a\nb **c» d**"), "«**a**\n**b c d**»")
    }

    func testAMarkerBetweenSpacesIsTextToTheEditorAndTheReadingView() {
        for (text, style) in [("==a == b==", MarkdownStyle.highlight), ("~~a ~~ b~~", .strikethrough), ("~~a ~ b~~", .strikethrough)] {
            let spans = MarkdownStyleScanner.spans(in: text as NSString, range: NSRange(location: 0, length: text.utf16.count))
            XCTAssertEqual(spans.filter { span in span.style == style }.map(\.range), [NSRange(location: 2, length: text.utf16.count - 4)], text)
        }
        XCTAssertFalse(ReadingInlineMarking.markingHighlights(in: "==a == b==").hasPrefix("=="))
    }

    /// The `==` that ends a highlight was read as the end of the address before it.
    func testAnAddressEndsWhereItsHighlightDoes() {
        XCTAssertEqual(WebAddressSyntax.addresses(in: "==see https://example.com/a==").map(\.location.absoluteString), ["https://example.com/a"])
        XCTAssertEqual(WebAddressSyntax.addresses(in: "https://example.com/?key=aGk== and ==b==").map(\.location.absoluteString), ["https://example.com/?key=aGk=="])
        XCTAssertEqual(WebAddressSyntax.addresses(in: "==b== https://example.com/?key=aGk==").map(\.location.absoluteString), ["https://example.com/?key=aGk=="])
        XCTAssertEqual(WebAddressSyntax.addresses(in: "https://a.example/?key=aGk== https://b.example/?key=bGk==").map(\.location.absoluteString),
                       ["https://a.example/?key=aGk==", "https://b.example/?key=bGk=="], "The first address's own == opens no highlight.")
        XCTAssertEqual(WebAddressSyntax.addresses(in: "==https is https://a.example/a== and ==b https://b.example/b==").map(\.location.absoluteString),
                       ["https://a.example/a", "https://b.example/b"])
    }

    // MARK: Backslashes and emoji at the selection's ends

    /// The selection took half of the emoji after a backslash in, and the emoji was lost from the note.
    func testABackslashThatIsTextAtTheSelectionsEndStaysOutside() {
        XCTAssertEqual(toggling("**", "«C:\\»🔴 x"), "**«C:»**\\🔴 x")
        XCTAssertEqual(toggling("**", "«C:\\\\»🔴 x"), "**«C:\\\\»**🔴 x", "An escaped backslash escapes nothing after it.")
        XCTAssertEqual(toggling("**", "«see C:\\»Users"), "**«see C:»**\\Users")
        XCTAssertEqual(toggling("**", "«one\\\r\ntwo\\\r\n»three"), "«**one**\\\r\n**two**»\\\r\nthree", "The backslash of a line break stays one.")
        XCTAssertEqual(toggling("==", "«say \\»"), "==«say»== \\")
    }

    /// The emoji a line begins with became its highlight's colour, hidden, and Highlight pressed again took it from the note.
    func testAnEmojiBeforeTheTextIsNotTakenForTheHighlightsColour() {
        XCTAssertEqual(toggling("==", "«🔴 Urgent call»"), "🔴 ==«Urgent call»==")
        XCTAssertEqual(toggling("==", "«🔴 Urgent\n- 🟢🟢 fine»"), "🔴 «==Urgent==\n- 🟢🟢 ==fine==»")
        XCTAssertEqual(toggling("==", toggling("==", "«🔴 Urgent\n🟢 fine»")), "🔴 «Urgent\n🟢 fine»")
        XCTAssertEqual(toggling("==", "==«🔴red»=="), "«red»", "The colour of a highlight goes with it.")
    }

    /// The asterisk of `\* required` made bold and plain again made the line a list item.
    func testTheBackslashThatKeepsALineFromBeingAListItemStays() {
        for marked in ["«\\* required»", "- «\\* a» b", "«\\*» required", "> «\\*» required\nnext", "«\\*»\nnext", "«\\*\\*\\*»", "- «\\*\\*\\*»\nnext"] {
            for marker in ["**", "*"] { XCTAssertEqual(toggling(marker, toggling(marker, marked)), marked, marker) }
        }
    }

    /// Bold could not be taken off lines of which one begins or ends with an italic phrase.
    func testMarkupOverLinesThatEndWithAPhraseOfTheOtherIsTakenOff() {
        for (marker, marked) in [("**", "«said *two it*\nnext»"), ("**", "«*two it* said\nnext»"), ("*", "«said **two**\nnext»"), ("*", "«a *b*\nc»")] {
            let first = toggling(marker, marked)
            XCTAssertEqual(toggling(marker, first), marked, first)
        }
    }

    func testAnEqualsSignThatEndsTheSelectionStaysOutsideTheHighlight() {
        XCTAssertEqual(toggling("==", "«so =» x"), "==«so»== = x")
        XCTAssertEqual(toggling("~~", "«a ~»"), "~~«a»~~ ~")
    }

    /// The colour chosen twice with no word at the cursor wrote `==🔴🔴==`.
    func testAnEmptyColouredHighlightIsTakenAwayOrRecoloured() {
        let text = "a ==🔴== b" as NSString, cursor = NSRange(location: 6, length: 0)
        XCTAssertEqual(HighlightColorEditing.highlighting(in: text, selection: cursor, color: .red),
                       MarkdownTextEdit(range: NSRange(location: 2, length: 6), replacement: "", selectionAfter: NSRange(location: 2, length: 0)))
        XCTAssertEqual(HighlightColorEditing.highlighting(in: text, selection: cursor, color: .green),
                       MarkdownTextEdit(range: NSRange(location: 2, length: 6), replacement: "==🟢==", selectionAfter: cursor))
    }

    /// Strikethrough on coloured text wrote `~~~={…}text=~~~`: a code block that took the rest of the note, or a colour lost to backslashes.
    func testStrikethroughGoesInsideTheMarksOfColouredText() {
        XCTAssertEqual(toggling("~~", "«~={#e93147}red=~»\nnext"), "~={#e93147}~~«red»~~=~\nnext")
        XCTAssertEqual(toggling("~~", "«~={#e93147}red=~, and» more"), "~={#e93147}~~«red=~, and»~~ more")
        XCTAssertEqual(toggling("~~", "«and ~={berry}red=~» more"), "~~«and ~={berry}red»~~=~ more")
        XCTAssertEqual(toggling("~~", "«a ~ b ~={#e93147}red=~ c»"), "~~«a ~ b ~={#e93147}red=~ c»~~", "The colour's own marks get no backslash.")
        let lines = toggling("~~", "«    - ~={#e93147}red=~ x\n~={#e93147}red=~»")
        XCTAssertEqual(lines, "    - ~={#e93147}«~~red=~ x~~\n~={#e93147}~~red~~»=~")
        XCTAssertEqual(toggling("~~", lines), "    - ~={#e93147}«red=~ x\n~={#e93147}red»=~")
    }

    func testASelectionThatEndsInAColoursMarkLeavesTheMarkWhole() {
        XCTAssertEqual(toggling("*", "«a ~={#e93147}red=»~ b"), "*«a ~={#e93147}red»*=~ b")
        XCTAssertEqual(toggling("**", "~={#e9«3147}red=~ b»"), "~={#e93147}**«red=~ b»**")
        XCTAssertEqual(toggling("~~", "«»~={#e93147}red=~"), "~={#e93147}~~«»red~~=~")
        XCTAssertEqual(toggling("==", "~={#e93147}red«=~ b»"), "~={#e93147}red=~ ==«b»==")
        XCTAssertEqual(toggling("==", "~={#e93147}red=«»~"), "~={#e93147}==red«»===~")
    }

    /// With the name in a colour's mark double-clicked, or the mark alone selected, the markers were written into the mark and the colour was gone.
    func testAColoursMarkAloneMeansTheColouredText() {
        XCTAssertEqual(toggling("**", "a ~={«berry»}red one=~"), "a ~={berry}**«»red** one=~")
        XCTAssertEqual(toggling("~~", "a ~={#e«93»147}red=~"), "a ~={#e93147}~~«»red~~=~")
        XCTAssertEqual(toggling("==", "a «~={berry}»red=~"), "a ~={berry}==«»red===~")
        XCTAssertEqual(toggling("*", "«a ~={berry}»red=~ b"), "*«a»* ~={berry}red=~ b", "An opening mark at the end colours no selected text.")
    }

    /// Strikethrough written around a colour's marks, as the button did, comes off, and the colour stays.
    func testStrikethroughAroundAColoursMarksComesOff() {
        XCTAssertEqual(toggling("~~", "a «~~~={#e93147}red=~~~» b"), "a ~={#e93147}«red»=~ b")
        XCTAssertFalse(toggling("~~", "a «~~~={#e93147}red=~~~, and» b").contains("\\"))
    }

    /// `~~~~~` and `$$$` are no markup: each press made the run longer.
    func testAMarkersOwnCharacterAloneStaysAsItIs() {
        for (marker, line) in [("~~", "a «~» b"), ("~~", "**a «~» b**"), ("$", "a «$» b"), ("$", "==a «$» b=="), ("$", "$a$ «$» b")] {
            XCTAssertEqual(toggling(marker, line), line)
        }
        XCTAssertEqual(toggling("**", "a «~» b"), "a **«~»** b")
        XCTAssertEqual(toggling("~~", "a «~~~~» b"), "a «» b", "An empty pair goes.")
    }

    /// `[x](http://`exam`ple.org)` leads to another address, and a comment in code is code.
    func testCodeFormulasAndCommentsTakeTheLinkTheyCutWhole() {
        for marker in ["`", "$", "%%"] {
            for (line, commented) in [("[x](http://«exam»ple.org) b", "«[x](http://example.org)» b"), ("http://«exam»ple.org b", "«http://example.org» b"),
                                      ("[[No«te»|x]] b", "«[[Note|x]]» b"), ("a «b ![[pic»ture.png]]", "a «b ![[picture.png]]»"), ("[^a«b»c]", "«[^abc]»")] {
                XCTAssertEqual(toggling(marker, line), commented.replacingOccurrences(of: "«", with: marker + "«").replacingOccurrences(of: "»", with: "»" + marker), line)
            }
            XCTAssertEqual(toggling(marker, "[one «two»](http://a.org)"), "[one \(marker)«two»\(marker)](http://a.org)", "The words shown have markup of their own.")
        }
        XCTAssertEqual(toggling("%%", "a `co«de` te»xt"), "a %%«`code` te»%%xt")
        XCTAssertEqual(toggling("`", "[x](http://`«exam»`ple.org)"), "[x](http://«exam»ple.org)", "What an earlier press wrote comes off.")
    }

    /// The first `%%` was code, and the second hid all of the note after it.
    func testACommentFromCodeToTheTextAfterItTakesTheCodeWhole() {
        for (selected, commented) in [
            ("```\nco«de\n```\nte»xt", "%%\n«```\ncode\n```\nte»%%xt"), ("te«xt\n```\nco»de\n```\nb", "te%%«xt\n```\ncode\n```»\n%%\nb"),
            ("> ```\n> c«o\n> ```\n>\n> te»xt", "%%\n«> ```\n> co\n> ```\n>\n> te»%%xt"), ("$$\nx«y\n$$\nte»xt", "%%«$$\nxy\n$$\nte»%%xt"),
            ("---\na: «b\n---\nte»xt", "---\na: b\n---\n%%«te»%%xt"), ("a\r\n«b\r\n```\r\nc»c\r\n```\r\n", "a\r\n%%«b\r\n```\r\ncc\r\n```»\r\n%%\r\n"),
            ("```\nco\n```«\nte»xt", "```\nco\n```\n%%«te»%%xt")
        ] {
            XCTAssertEqual(toggling("%%", selected), commented)
            let withoutSelection = selected.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
            XCTAssertEqual(toggling("%%", commented).replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: ""), withoutSelection, "Pressed again.")
        }
        XCTAssertEqual(toggling("%%", "```\nco«d»e\n```"), "```\nco%%«d»%%e\n```", "Inside one block the markers are the writer's code.")
    }

    /// "%%```" opens no code and "```%%" does: the links below a commented code block were read as code.
    func testTheTextBelowACommentedCodeBlockStaysText() throws {
        let commented = toggling("%%", "«```\ncode\n```»\n\n[[Below]]\n")
        XCTAssertEqual(commented, "%%\n«```\ncode\n```»\n%%\n\n[[Below]]\n")
        let note = commented.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
        XCTAssertEqual(try MarkdownSemantics.parse(note).links.map(\.target), ["Below"])
        XCTAssertEqual(toggling("%%", commented), "«```\ncode\n```»\n\n[[Below]]\n")
        XCTAssertEqual(toggling("%%", "%%a%%\n«b\n%%c%%\n```\nd\n```»"), "%%a%%\n%%«b\nc\n```\nd\n```»\n%%", "Comments in it join the one made.")
    }

    /// Code under a list marker and code never closed left an empty line behind, and `~~~` right before the closing marker lost a tilde.
    func testACommentAroundCodeIsTakenOffWithNothingLeftOrLost() {
        for marked in ["a\n«- ```\n  c\n  ```»\nb", "a\n«1. ~~~js\n   c\n   ~~~»\nb", "a\n«b\n```\nnever closed»", "a\r\n«- ```\r\n  c\r\n  ```»\r\nb"] {
            XCTAssertEqual(toggling("%%", toggling("%%", marked)), marked)
        }
        for lineBreak in ["\n", "\r\n"] {
            let commented = ["«%%a", "b", "~~~%%»", "c"].joined(separator: lineBreak)
            XCTAssertEqual(toggling("%%", commented), ["«a", "b", "~~~»", "c"].joined(separator: lineBreak))
        }
    }

    /// With a marker right before its `$$` the formula's `~~~x` opened code, and the links below were lost to the index.
    func testTheTextBelowACommentedFormulaWithAFenceStaysText() throws {
        let marked = "«$$\n~~~x\n$$»\n\n[[Below]]\n", commented = toggling("%%", marked)
        XCTAssertEqual(commented, "%%\n«$$\n~~~x\n$$»\n%%\n\n[[Below]]\n")
        let note = commented.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
        XCTAssertEqual(try MarkdownSemantics.parse(note).links.map(\.target), ["Below"])
        XCTAssertEqual(toggling("%%", commented), marked)
    }

    /// A second press wrote `%%%% b %%%%`, two empty comments with the text showing between them.
    func testACommentWithSpacesAtItsEndsIsTakenOffAgain() {
        for marked in ["a« b »c", "a« b\n\nc »d"] {
            let first = toggling("%%", marked)
            XCTAssertEqual(toggling("%%", first), marked, first)
        }
        XCTAssertEqual(toggling("%%", "%%a%%« and »%%b%%"), "%%a%%%%« and »%%%%b%%", "The markers beside it are those of two other comments.")
        XCTAssertEqual(toggling("%%", "%%a\nb «»c%%"), "a\nb «»c", "A comment over several lines is left from any of them.")
    }

    /// Italic from inside an italic phrase to the end of the bold one around it took one of the bold's asterisks.
    func testItalicToTheEndOfABoldPhraseLeavesTheBoldWhole() {
        XCTAssertEqual(toggling("*", "**one *«two* three»** four"), "**one *«two three»*** four")
    }

    /// With the cursor in a link's address or a wikilink, the markers went inside it and took the link apart.
    func testTheWordAtTheCursorTakesItsLinkOrCodeWhole() {
        XCTAssertEqual(toggling("**", "see [[My No«»te]] x"), "see **[[My No«»te]]** x")
        XCTAssertEqual(toggling("==", "[a](http://exa«»mple.org)"), "==[a](http://exa«»mple.org)==")
        XCTAssertEqual(toggling("*", "`let a«»b = 1`"), "*`let a«»b = 1`*")
        XCTAssertEqual(toggling("**", "[some wo«»rd](u)"), "[some **wo«»rd**](u)")
        XCTAssertEqual(toggling("**", "a #pro«»ject b"), "a **#pro«»ject** b", "A marker after the # ends the tag.")
        XCTAssertEqual(toggling("~~", "a[^no«»te]"), "a~~[^no«»te]~~")
        XCTAssertEqual(toggling("**", "a^[no«»te]"), "a^[**no«»te**]")
        XCTAssertEqual(toggling("%%", "[[My No«»te]]"), "%%[[My No«»te]]%%")
        XCTAssertEqual(toggling("*", "<http://x«».org> b"), "*<http://x«».org>* b", "A marker inside the brackets ends the link.")
        let edit = HighlightColorEditing.highlighting(in: "[a](http://exa.org)", selection: NSRange(location: 12, length: 0), color: nil)
        XCTAssertEqual(edit.replacement, "==[a](http://exa.org)==")
    }

    /// Each line's phrase was looked for in the whole note, from its first line: a long note selected whole took minutes.
    func testManyLinesAreEachReadAlone() {
        let line = "- a **b** c 2**3 and [two](u) more\n", lineCount = 2_000
        let text = String(repeating: line, count: lineCount)
        let start = ContinuousClock.now
        let edit = MarkdownEditing.togglingWrap("**", in: text as NSString, selection: NSRange(location: 0, length: text.utf16.count))
        XCTAssertEqual(edit.replacement.components(separatedBy: "**a b c 2\\*\\*3 and [two](u) more**").count, lineCount + 1)
        SharedRunner.assertWithinTimingBudget(ContinuousClock.now - start, isLessThan: .seconds(5))
    }
}
