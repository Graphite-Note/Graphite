/**
 * File: StyledTextDraftTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Lines styled again after typing get the styles they always got, and text that keeps its styles is not
 *              touched, which had TextKit lay out and draw it a second time at every letter.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

import GraphiteCore
import XCTest
@testable import GraphiteUI

@MainActor
final class StyledTextDraftTests: XCTestCase {
    /// A line of every kind the styler knows, with neighbors that depend on each other.
    private static let note = """
    # Heading with `code` and $x^2$

    Plain text, **bold**, *italic*, ==marked==, [[Note|a link]], #tag and $E = mc^2$ 😀 to the end.
    The line under it.
    Then ==another **bold** mark== and #more after it.

    Setext heading
    ---

    - A list item
      - nested, with ~={#E03E3E}red=~ words
    - [ ] a task
    - [x] a done one مهمة

    > A quote over
    > two lines

    > [!tip] A callout
    > ```swift
    > let quoted = 1
    > ```

    ```swift
    let first = 1
    let second = "two"
    let third = 3
    ```

    <span style="color:#00aa00;font-size:120%">Green, larger</span> and a footnote[^1].

    [^1]: The footnote.
    """

    /// A theme that draws a shape of its own wherever one can.
    private static let theme: NoteThemeStyle = {
        var light = ThemeModeTokens()
        light.highlightRadius = 6
        light.tagBackground = ThemeColor(red: 0.8, green: 0.9, blue: 1)
        light.checkboxRadius = 8
        light.checkboxBorderWidth = 2
        light.headings = light.headings.map { heading in
            var heading = heading
            heading.prefix = "§"
            return heading
        }
        return NoteThemeStyle(tokens: VaultThemeTokens(fingerprint: "test", themeName: "Test", light: light, dark: light))
    }()

    private func styler(_ mode: EditingMode, theme: NoteThemeStyle? = nil) -> MarkdownTextStyler {
        var configuration = EditorConfiguration()
        configuration.mode = mode
        configuration.theme = theme
        return MarkdownTextStyler(configuration: configuration, accentColor: .systemPurple)
    }

    private func style(_ text: NSTextStorage, edited range: NSRange, cursor: Int, by styler: MarkdownTextStyler, writesOnlyDifferences: Bool) {
        styler.applyStyles(to: text, editedRange: range, restyleEverything: false,
                           revealedMarkup: RevealedMarkup(selection: NSRange(location: cursor, length: 0), in: text.mutableString),
                           concealedBlocks: [], writesOnlyDifferences: writesOnlyDifferences)
    }

    /// Text typed at the start, in the middle and at the end of every line, markup among it, and taken away again.
    func testTypedLinesAreStyledAsWhenEveryStyleIsSet() {
        for (mode, theme) in [(EditingMode.livePreview, nil), (.source, nil), (.livePreview, Self.theme), (.source, Self.theme)] {
            let styler = styler(mode, theme: theme), name = "\(mode)\(theme == nil ? "" : ", themed")"
            var places: [Int] = []
            let source = Self.note as NSString
            source.enumerateSubstrings(in: NSRange(location: 0, length: source.length), options: .byLines) { _, line, _, _ in
                let middle = source.rangeOfComposedCharacterSequence(at: min(line.location + line.length / 2, source.length - 1)).location
                places += [line.location, middle, NSMaxRange(line)]
            }
            for place in places {
                for typed in ["a", "*", "`", "/*", "#", "\n", "é😀"] {
                    let expected = NSTextStorage(string: Self.note), drafted = NSTextStorage(string: Self.note)
                    for (text, writesOnlyDifferences) in [(expected, false), (drafted, true)] {
                        styler.applyStyles(to: text, editedRange: NSRange(), restyleEverything: true, revealedMarkup: nil, concealedBlocks: [])
                        // As the editor sets them for the next letter (`MarkdownEditorStyling.typingAttributes(at:in:)`).
                        let isLineStart = place == 0 || source.character(at: place - 1) == 10
                        let attributes = isLineStart ? nil : styler.typingAttributes(afterCharacterAt: place - 1, in: text)
                        let typedText = NSAttributedString(string: typed, attributes: attributes ?? styler.typingAttributes)
                        text.replaceCharacters(in: NSRange(location: place, length: 0), with: typedText)
                        style(text, edited: NSRange(location: place, length: typedText.length), cursor: place + typedText.length, by: styler,
                              writesOnlyDifferences: writesOnlyDifferences)
                    }
                    assertSameStyles(drafted, expected, "\(name): “\(typed)” at \(place)")
                    for (text, writesOnlyDifferences) in [(expected, false), (drafted, true)] {
                        text.replaceCharacters(in: NSRange(location: place, length: (typed as NSString).length), with: "")
                        style(text, edited: NSRange(location: place, length: 0), cursor: place, by: styler, writesOnlyDifferences: writesOnlyDifferences)
                    }
                    assertSameStyles(drafted, expected, "\(name): “\(typed)” deleted at \(place)")
                }
            }
        }
    }

    private func assertSameStyles(_ text: NSTextStorage, _ expected: NSTextStorage, _ message: String) {
        guard text.string == expected.string else { return XCTFail("\(message): other characters") }
        var location = 0
        while location < expected.length {
            var run = NSRange(), expectedRun = NSRange()
            let styles = text.attributes(at: location, effectiveRange: &run), expectedStyles = expected.attributes(at: location, effectiveRange: &expectedRun)
            for name in Set(styles.keys).union(expectedStyles.keys) where !looksTheSame(styles[name], expectedStyles[name]) {
                let found = String(describing: styles[name]), wanted = String(describing: expectedStyles[name])
                return XCTFail("\(message): \(name.rawValue) at \(location) is \(found), not \(wanted)")
            }
            location = min(NSMaxRange(run), NSMaxRange(expectedRun))
        }
        // One object is one formula or one box, however many fonts and colors the text under it has.
        for name in ConcealedReplacement.drawnStyleKeys {
            XCTAssertEqual(ranges(of: name, in: text), ranges(of: name, in: expected), "\(message): \(name.rawValue) is drawn over other text")
        }
    }

    private func ranges(of name: NSAttributedString.Key, in text: NSTextStorage) -> [NSRange] {
        var ranges: [NSRange] = []
        text.enumerateAttribute(name, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if value != nil { ranges.append(range) }
        }
        return ranges
    }

    /// Typed at every place of a line, a letter leaves a rounded highlight one box, also with bold text in it.
    func testARoundedHighlightStaysOneBoxWhereverALetterIsTyped() {
        let note = "Plain ==marked words== and #tag here, ~~out~~ and $E = mc^2$ end.\nNext ==another **bold** mark== line.\n"
        for mode in [EditingMode.livePreview, .source] {
            let styler = styler(mode, theme: Self.theme)
            for place in 0..<(note as NSString).length {
                let texts = [false, true].map { writesOnlyDifferences in
                    let text = NSTextStorage(string: note)
                    let cursor = RevealedMarkup(selection: NSRange(location: place, length: 0), in: text.mutableString)
                    styler.applyStyles(to: text, editedRange: NSRange(), restyleEverything: true, revealedMarkup: cursor, concealedBlocks: [])
                    let isLineStart = place == 0 || text.mutableString.character(at: place - 1) == 10
                    let attributes = isLineStart ? nil : styler.typingAttributes(afterCharacterAt: place - 1, in: text)
                    text.replaceCharacters(in: NSRange(location: place, length: 0),
                                           with: NSAttributedString(string: "a", attributes: attributes ?? styler.typingAttributes))
                    style(text, edited: NSRange(location: place, length: 1), cursor: place + 1, by: styler, writesOnlyDifferences: writesOnlyDifferences)
                    return text
                }
                assertSameStyles(texts[1], texts[0], "\(mode) at \(place)")
            }
        }
    }

    /// Values without an equality of their own are described: each styling makes its own.
    private func looksTheSame(_ value: Any?, _ expected: Any?) -> Bool {
        guard let value = value as? NSObject, let expected = expected as? NSObject else { return value == nil && expected == nil }
        return value.isEqual(expected) || Swift.type(of: value) == Swift.type(of: expected) && value.superclass == NSObject.self
    }

    /// A letter typed in ordinary text, a heading, a list or a quote changes no style, on its own line or beside it.
    func testALetterThatChangesNoStyleSetsNone() throws {
        for words in ["The line under it", "# Heading with", "- A list item", "A quote over", "Plain text"] {
            let styling = MarkdownEditorStyling(configuration: EditorConfiguration(), propertiesSource: .afterEditSource(isShown: false),
                                                detachedViewsBudgetMegabytes: 1)
            let place = NSMaxRange((Self.note as NSString).range(of: words)) - 2
            let textView = StubStyledTextView(text: Self.note, selection: NSRange(location: place, length: 0))
            styling.restyleEverything(in: textView)
            // The first letter takes the styler's attributes; from then on each takes those of the one before it.
            typeLetter("a", at: place, in: textView, styling)
            var stylesSet = 0
            let observer = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification,
                                                                  object: textView.styledTextStorage, queue: nil) { _ in
                MainActor.assumeIsolated {
                    if !textView.styledTextStorage.editedMask.contains(.editedCharacters) { stylesSet += 1 }
                }
            }
            defer { NotificationCenter.default.removeObserver(observer) }
            typeLetter("b", at: place + 1, in: textView, styling)
            XCTAssertEqual(stylesSet, 0, "A letter in “\(words)”.")
            typeLetter("*", at: place + 2, in: textView, styling)
            typeLetter("c", at: place + 3, in: textView, styling)
            typeLetter("*", at: place + 4, in: textView, styling)
            XCTAssertGreaterThan(stylesSet, 0, "Italic text made in “\(words)” is styled.")
        }
    }

    private func typeLetter(_ letter: String, at place: Int, in textView: StubStyledTextView, _ styling: MarkdownEditorStyling) {
        let text = textView.styledTextStorage
        text.replaceCharacters(in: NSRange(location: place, length: 0), with: NSAttributedString(string: letter, attributes: textView.typingAttributes))
        textView.moveSelection(to: NSRange(location: place + 1, length: 0))
        styling.restyle(NSRange(location: place, length: 1), in: textView, writesOnlyDifferences: true)
    }

    /// Text composed after hidden or drawn markup would be hidden with it until it is committed.
    func testALetterTakesNothingFromMarkup() throws {
        let styler = styler(.livePreview)
        let text = NSTextStorage(string: "# A **bold** word\nand $x$ too")
        styler.applyStyles(to: text, editedRange: NSRange(), restyleEverything: true, revealedMarkup: nil, concealedBlocks: [])
        let source = text.mutableString
        XCTAssertNil(styler.typingAttributes(afterCharacterAt: source.range(of: "**").location, in: text), "Hidden markers.")
        XCTAssertNil(styler.typingAttributes(afterCharacterAt: source.range(of: "$x$").location + 2, in: text), "A drawn formula.")
        let inHeading = try XCTUnwrap(styler.typingAttributes(afterCharacterAt: source.range(of: "word").location, in: text))
        let headingFont = try XCTUnwrap(inHeading[.font] as? PlatformFont), baseFont = try XCTUnwrap(styler.typingAttributes[.font] as? PlatformFont)
        XCTAssertGreaterThan(headingFont.pointSize, baseFont.pointSize)
    }

    /// Below the lines, code is colored again in the note itself when a comment is opened in them.
    func testStylesSetBelowTheLinesReachTheNote() {
        let text = NSTextStorage(string: "one\ntwo\nthree\n")
        let draft = StyledTextDraft(of: NSRange(location: 4, length: 4), in: text)
        draft.addAttribute(.kern, value: 2, range: NSRange(location: 2, length: 9))
        XCTAssertNil(text.attribute(.kern, at: 5, effectiveRange: nil), "The lines wait for the differences to be written.")
        XCTAssertEqual(text.attribute(.kern, at: 2, effectiveRange: nil) as? Int, 2)
        XCTAssertEqual(text.attribute(.kern, at: 9, effectiveRange: nil) as? Int, 2)
        XCTAssertNil(text.attribute(.kern, at: 12, effectiveRange: nil))
        var run = NSRange()
        _ = draft.attributes(at: 5, effectiveRange: &run)
        XCTAssertEqual(run, NSRange(location: 4, length: 4))
        XCTAssertTrue(draft.writeDifferences())
        XCTAssertEqual(text.attribute(.kern, at: 5, effectiveRange: nil) as? Int, 2)
        XCTAssertFalse(StyledTextDraft(of: NSRange(location: 4, length: 4), in: text).writeDifferences(), "Nothing is left to write.")
    }
}
