import XCTest
@testable import GraphiteCore

/// Highlights in six colours, each written as its emoji right after the opening `==` (requested 2026-12-19, #470): what
/// the editor's scanner and the reading view find, and the edits the keyboard and the menus make.
final class HighlightColorTests: XCTestCase {
    private func spans(of text: String) -> [MarkdownStyleSpan] {
        let source = text as NSString
        return MarkdownStyleScanner.spans(in: source, range: NSRange(location: 0, length: source.length))
    }

    private func substrings(of text: String, where isIncluded: (MarkdownStyle) -> Bool) -> [String] {
        spans(of: text).filter { span in isIncluded(span.style) }.map { span in (text as NSString).substring(with: span.range) }
    }

    /// The text after the edit, with `|` at the cursor or `[` and `]` around the selection.
    private func applying(_ edit: MarkdownTextEdit?, to text: String) throws -> String {
        let edit = try XCTUnwrap(edit)
        let result = NSMutableString(string: text)
        result.replaceCharacters(in: edit.range, with: edit.replacement)
        let selection = edit.selectionAfter
        if selection.length == 0 { result.insert("|", at: selection.location) } else {
            result.insert("]", at: NSMaxRange(selection))
            result.insert("[", at: selection.location)
        }
        return result as String
    }

    func testEachEmojiNamesItsColour() {
        let written = ["==🔴Important==", "==🟠Follow up==", "==🟡Remember this==", "==🟢Completed==", "==🔵Reference==", "==🟣Idea=="]
        let colors = written.map { line in
            spans(of: line).compactMap { span -> HighlightColor? in
                if case .coloredHighlight(let color) = span.style { return color }
                return nil
            }
        }
        XCTAssertEqual(colors, HighlightColor.allCases.map { color in [color] })
        XCTAssertEqual(substrings(of: "==🔵Reference==") { style in style == .coloredHighlight(.blue) }, ["Reference"])
    }

    func testTheEmojiIsPartOfTheOpeningMarkerSoLivePreviewHidesIt() {
        XCTAssertEqual(substrings(of: "a ==🔴Important== b") { style in style == .concealableMarker }, ["==🔴", "=="])
        // A keyboard's variation selector after the emoji goes with it.
        XCTAssertEqual(substrings(of: "==🔴\u{FE0F}Important==") { style in style == .concealableMarker }, ["==🔴\u{FE0F}", "=="])
        XCTAssertEqual(substrings(of: "==🔴\u{FE0F}Important==") { style in style == .coloredHighlight(.red) }, ["Important"])
    }

    func testAHighlightWithoutAColourEmojiStaysPlain() {
        XCTAssertEqual(substrings(of: "==mark==") { style in style == .highlight }, ["mark"])
        XCTAssertEqual(substrings(of: "==🙂 smile==") { style in style == .highlight }, ["🙂 smile"], "Another emoji is the highlight's text.")
        XCTAssertEqual(substrings(of: "==🔴==") { style in style == .highlight }, ["🔴"], "An emoji alone is the text, not a colour.")
    }

    func testTheReadingViewMarksTheColourAndDropsTheEmoji() {
        let marked = ReadingInlineMarking.markingHighlights(in: "A ==🟢Completed== and ==plain==")
        let start = String(ReadingMarkers.coloredHighlightStartMarker), nameEnd = String(ReadingMarkers.colorHexEndMarker)
        let end = String(ReadingMarkers.coloredHighlightEndMarker)
        XCTAssertEqual(marked, "A \(start)green\(nameEnd)Completed\(end) and \(ReadingMarkers.highlightStartMarker)plain\(ReadingMarkers.highlightEndMarker)")
    }

    func testANotesOwnMarkerCharactersOfColouredHighlightsAreEscaped() {
        let own = "\u{E012}\u{E013}"
        XCTAssertFalse(ReadingMarkers.escaping(own).contains("\u{E012}"))
        XCTAssertEqual(ReadingMarkers.escaping(own).unicodeScalars.filter { scalar in scalar == ReadingMarkers.escapeLead }.count, 2)
    }

    func testAColourHighlightsTheWordOrTheSelection() throws {
        XCTAssertEqual(try applying(HighlightColorEditing.highlighting(in: "say hel|lo".noCursor, selection: "say hel|lo".cursor, color: .red), to: "say hello"),
                       "say ==🔴hel|lo==")
        XCTAssertEqual(try applying(HighlightColorEditing.highlighting(in: "say hello", selection: NSRange(location: 0, length: 3), color: .purple), to: "say hello"),
                       "==🟣[say]== hello")
        XCTAssertEqual(try applying(HighlightColorEditing.highlighting(in: "a  b", selection: NSRange(location: 2, length: 0), color: .green), to: "a  b"),
                       "a ==🟢|== b", "With no word, an empty highlight waits for typing.")
        XCTAssertEqual(try applying(HighlightColorEditing.highlighting(in: "hello", selection: NSRange(location: 2, length: 0), color: nil), to: "hello"),
                       "==he|llo==", "Default writes the theme's own highlight.")
    }

    func testAColourInsideAHighlightRecoloursIt() throws {
        let text = "==🔴Important== text"
        let insideImportant = NSRange(location: 7, length: 0)
        XCTAssertEqual(try applying(HighlightColorEditing.highlighting(in: text as NSString, selection: insideImportant, color: .blue), to: text),
                       "==🔵Imp|ortant== text")
        XCTAssertEqual(try applying(HighlightColorEditing.highlighting(in: "==plain==", selection: NSRange(location: 4, length: 0), color: .orange), to: "==plain=="),
                       "==🟠pl|ain==")
        XCTAssertEqual(try applying(HighlightColorEditing.highlighting(in: text as NSString, selection: insideImportant, color: nil), to: text),
                       "==Imp|ortant== text", "Default takes the colour away and keeps the highlight.")
    }

    func testTheColourItHasAlreadyTakesTheHighlightAway() throws {
        let text = "==🔴Important== text"
        XCTAssertEqual(try applying(HighlightColorEditing.highlighting(in: text as NSString, selection: NSRange(location: 7, length: 0), color: .red), to: text),
                       "Imp|ortant text")
        XCTAssertEqual(try applying(HighlightColorEditing.highlighting(in: "==plain==", selection: NSRange(location: 4, length: 0), color: nil), to: "==plain=="),
                       "pl|ain")
    }

    func testHighlightTakesAColouredHighlightAway() throws {
        let text = "a ==🔴Important== b"
        let atCursor = MarkdownEditing.togglingWrap("==", in: text as NSString, selection: NSRange(location: 9, length: 0))
        XCTAssertEqual(try applying(atCursor, to: text), "a Imp|ortant b")
        let word = (text as NSString).range(of: "Important")
        XCTAssertEqual(try applying(MarkdownEditing.togglingWrap("==", in: text as NSString, selection: word), to: text), "a [Important] b")
    }

    /// Recoloured with its markers selected, the highlight's selection reached into the text after it, and the next colour
    /// chosen wrote its markers there.
    func testRecolouringAHighlightSelectedWithItsMarkersSelectsItsText() throws {
        let text = "==plain== text", markersAndText = NSRange(location: 0, length: 9)
        let red = HighlightColorEditing.highlighting(in: text as NSString, selection: markersAndText, color: .red)
        XCTAssertEqual(try applying(red, to: text), "==🔴[plain]== text")
        let redText = "==🔴plain== text"
        let blue = HighlightColorEditing.highlighting(in: redText as NSString, selection: red.selectionAfter, color: .blue)
        XCTAssertEqual(try applying(blue, to: redText), "==🔵[plain]== text", "Another colour changes the same highlight.")
        XCTAssertEqual(try applying(HighlightColorEditing.highlighting(in: redText as NSString, selection: NSRange(location: 0, length: 11), color: nil), to: redText),
                       "==[plain]== text")
    }

    /// Remove Highlight, offered with a word of a highlight selected, wrote a highlight inside the highlight.
    func testHighlightTakesThePlainHighlightAwayFromAPartOfItsText() throws {
        let text = "a ==one two three== b"
        let word = (text as NSString).range(of: "two")
        XCTAssertEqual(try applying(MarkdownEditing.togglingWrap("==", in: text as NSString, selection: word), to: text), "a one [two] three b")
        let firstWord = (text as NSString).range(of: "one")
        XCTAssertEqual(try applying(MarkdownEditing.togglingWrap("==", in: text as NSString, selection: firstWord), to: text), "a [one] two three b")
    }

    /// The colour went around all the lines, `==🔴- a\n- b==`: no highlight, and the first item was no item any more.
    func testAColourOverSeveralLinesHighlightsEachLinesText() {
        func plainText(_ edit: MarkdownTextEdit, in text: String) -> String { (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) }
        let text = "# Title\n- a \n- [ ] b\n\n> c"
        let all = NSRange(location: 0, length: (text as NSString).length)
        let red = HighlightColorEditing.highlighting(in: text as NSString, selection: all, color: .red)
        let redText = plainText(red, in: text)
        XCTAssertEqual(redText, "# ==🔴Title==\n- ==🔴a== \n- [ ] ==🔴b==\n\n> ==🔴c==")
        let green = HighlightColorEditing.highlighting(in: redText as NSString, selection: red.selectionAfter, color: .green)
        XCTAssertEqual(plainText(green, in: redText), redText.replacingOccurrences(of: "🔴", with: "🟢"))
        XCTAssertEqual(plainText(HighlightColorEditing.highlighting(in: redText as NSString, selection: red.selectionAfter, color: .red), in: redText), text,
                       "The same colour takes it off again.")
        let cut = "==🔴one== two\nthree"
        XCTAssertEqual(plainText(HighlightColorEditing.highlighting(in: cut as NSString, selection: NSRange(location: 6, length: 13), color: .green), in: cut),
                       "==🟢one two==\n==🟢three==", "A highlight the selection begins in is taken whole.")
        XCTAssertEqual(plainText(HighlightColorEditing.highlighting(in: "say hello x", selection: NSRange(location: 4, length: 6), color: .red), in: "say hello x"),
                       "say ==🔴hello== x")
    }

    func testHighlightsInsideTheSelectionJoinTheNewOne() throws {
        let text = "a ==🔴b== c"
        XCTAssertEqual(try applying(HighlightColorEditing.highlighting(in: text as NSString, selection: NSRange(location: 0, length: (text as NSString).length), color: .green), to: text),
                       "==🟢[a b c]==")
    }

    /// Highlight (⇧⌘H) over text holding a coloured highlight left the colour's emoji in the text (HUNT-481).
    func testHighlightOverAColouredHighlightTakesItsColourWithItsMarkers() throws {
        let text = "a ==🔴b== c"
        let everything = NSRange(location: 0, length: (text as NSString).length)
        XCTAssertEqual(try applying(MarkdownEditing.togglingWrap("==", in: text as NSString, selection: everything), to: text), "==[a b c]==")
    }

    /// `==F = ma==` reads as a highlight, but Live Preview showed its markers and its colours could not be changed (HUNT-482).
    func testAHighlightMayHoldASingleEqualsSignAsInTheReadingView() throws {
        let text = "==🔴F = ma== and ==a=b== not a == b" as NSString
        let highlights = HighlightColorEditing.highlights(in: text, range: NSRange(location: 0, length: text.length))
        XCTAssertEqual(highlights.map { highlight in text.substring(with: highlight.contentRange) }, ["F = ma", "a=b"])
        XCTAssertEqual(highlights.map(\.color), [.red, nil])
        let comparison = "if a === b or c === d" as NSString
        XCTAssertEqual(HighlightColorEditing.highlights(in: comparison, range: NSRange(location: 0, length: comparison.length)), [])
    }

    func testTheEmojiOfAHighlightIsNotItsTextInSortingAndPreviews() {
        XCTAssertEqual(MarkdownTableEditing.visibleSortText(ofCellSource: "==🔴beta== 🔴 x"), "beta 🔴 x", "Only the emoji after an opening `==`.")
        XCTAssertEqual(String(NotePreviewSummary.inlineText("Say ==🔴Important== and ==🟣Idea== now 🔴").characters), "Say Important and Idea now 🔴")
    }

    func testReadAloudDoesNotSayTheColour() throws {
        let passages = try ReadAloudDocument.markdown("Say ==🔴Important== and ==🟣Idea== now.").passages
        XCTAssertEqual(passages.map(\.text).joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " "),
                       "Say Important and Idea now.")
    }

    func testTheHighlightAroundTheCursorHasItsColour() {
        let text = "x ==🟠Follow up== y" as NSString
        XCTAssertEqual(HighlightColorEditing.highlight(around: NSRange(location: 8, length: 0), in: text)?.color, .orange)
        XCTAssertNil(HighlightColorEditing.highlight(around: NSRange(location: 2, length: 0), in: text), "Before the opening `==` is outside.")
        XCTAssertNil(HighlightColorEditing.highlight(around: NSRange(location: 0, length: 1), in: text))
    }
}

private extension String {
    /// The text without its `|`.
    var noCursor: NSString { replacingOccurrences(of: "|", with: "") as NSString }
    /// Where the `|` is.
    var cursor: NSRange { NSRange(location: (self as NSString).range(of: "|").location, length: 0) }
}
