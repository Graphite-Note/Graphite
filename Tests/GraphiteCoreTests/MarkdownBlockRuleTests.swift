/**
 * File: MarkdownBlockRuleTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The reading-view and Live Preview rules Core decides: footnotes, heading links, callouts, embeds, block identifiers, reference links, raw HTML.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

/// Regression tests for the bug hunt's reading-view and Live Preview rules that Core decides
/// (HUNT-117 to HUNT-134): footnotes, heading links, callouts, embeds, block identifiers,
/// reference links, raw HTML. Each states what a note shows, not how the code gets there.
final class MarkdownBlockRuleTests: XCTestCase {
    private func callout(in blocks: [NotePreviewBlock]) -> (type: String, title: String, body: [NotePreviewBlock])? {
        for block in blocks {
            if case .callout(let type, let title, _, let body) = block { return (type, title, body) }
        }
        return nil
    }

    // MARK: Footnotes

    func testSecondParagraphOfAFootnoteBelongsToTheFootnote() {
        let text = "Ref[^1]\n\n[^1]: First paragraph.\n\n    Second paragraph, indented four spaces.\n\nAfter\n"
        let parsed = Footnotes.parse(text)
        XCTAssertEqual(parsed.definitions.map(\.text), ["First paragraph.\n\nSecond paragraph, indented four spaces."])
        let prepared = Footnotes.preparedForReading(text) { number in "{\(number)}" }
        XCTAssertEqual(prepared.text, "Ref{1}\n\n\nAfter\n", "The indented paragraph is not left in the note as a code block.")
        XCTAssertEqual(prepared.notes.map(\.text), ["First paragraph.\n\nSecond paragraph, indented four spaces."])
    }

    func testABlankLineThenTextThatIsNotIndentedEndsAFootnote() {
        let parsed = Footnotes.parse("Ref[^1]\n\n[^1]: Only this.\n\nNot part of it.\n")
        XCTAssertEqual(parsed.definitions.map(\.text), ["Only this."])
        XCTAssertEqual(parsed.definitions.first.map { ("Ref[^1]\n\n[^1]: Only this.\n\nNot part of it.\n" as NSString).substring(with: $0.range) }, "[^1]: Only this.\n")
    }

    func testAnInlineFootnoteMayHoldALinkOrBrackets() {
        let wiki = Footnotes.parse("Claim^[see [[Source note]] for details] more text").references
        XCTAssertEqual(wiki.map { $0.inlineText ?? "" }, ["see [[Source note]] for details"])
        let markdown = Footnotes.parse("Claim^[a [link](https://example.com) b] after").references
        XCTAssertEqual(markdown.map { $0.inlineText ?? "" }, ["a [link](https://example.com) b"])
        let prepared = Footnotes.preparedForReading("Claim^[see [[Source note]] for details] more text") { number in "{\(number)}" }
        XCTAssertEqual(prepared.text, "Claim{1} more text", "No stray bracket stays in the paragraph.")
    }

    func testAFootnoteReferenceInACommentTakesNoNumber() {
        let text = "%% maybe cite[^1] %% Text[^2]\n\n[^1]: Hidden\n[^2]: Shown\n"
        let numbers = Footnotes.referenceNumbers(in: text)
        XCTAssertEqual(numbers.map(\.number), [1], "Only the visible reference is numbered, and it is the first.")
        let notes = Footnotes.listed(in: text).map(\.note.text)
        XCTAssertEqual(notes.first, "Shown")
    }

    // MARK: Heading links

    func testALinkFindsAHeadingWhoseTitleHasPunctuation() {
        let body = "# One\n\n## Step 1: Setup\nthe steps\n\n## Next\nmore\n"
        let link = NotePreviewDocument.anchor(forHeading: "Step 1 Setup")
        XCTAssertEqual(NoteBlocks.embeddedPart(of: body, subpath: "Step 1 Setup"), "## Step 1: Setup\nthe steps\n")
        XCTAssertEqual(NotePreviewDocument.headingLineLocation(ofHeadingWithAnchor: link, in: body), (body as NSString).range(of: "## Step 1: Setup").location)
        XCTAssertNotNil(NoteBlocks.embeddedPart(of: body, subpath: "Step 1: Setup"), "The title as written still finds it.")
    }

    /// The Graphite Guide's tour lists its parts as `[[#Write by hand]]` over `## ~={#D9730D}Write by hand=~`; the
    /// colour's hex stayed in the heading's key, so no link of the list scrolled to its part.
    func testALinkFindsAHeadingWrittenInAColour() {
        let body = "## ~={#D9730D}Write by hand=~\nink\n\n## ~={#448361}Maths, code and diagrams=~\nmaths\n\n## ~={red}Named=~ colour\nn\n"
        let source = body as NSString
        XCTAssertEqual(NotePreviewDocument.headingLineLocation(ofHeadingWithAnchor: NotePreviewDocument.anchor(forHeading: "Write by hand"), in: body), 0)
        XCTAssertEqual(NotePreviewDocument.headingLineLocation(ofHeadingWithAnchor: NotePreviewDocument.anchor(forHeading: "Maths, code and diagrams"), in: body),
                       source.range(of: "## ~={#448361}").location)
        XCTAssertEqual(NoteBlocks.embeddedPart(of: body, subpath: "Named colour"), "## ~={red}Named=~ colour\nn\n")
        XCTAssertNotNil(NoteBlocks.embeddedPart(of: body, subpath: "~={#D9730D}Write by hand=~"), "The heading as written still finds it.")
        XCTAssertNil(NoteBlocks.embeddedPart(of: body, subpath: "D9730D Write by hand"), "The colour is no part of the heading's name.")
    }

    func testHeadingLinksIgnoreEveryCharacterObsidianStrips() {
        let body = "## Learning C#\nc\n\n## Ratio a|b ^c [d]\nr\n"
        XCTAssertNotNil(NoteBlocks.embeddedPart(of: body, subpath: "Learning C"))
        XCTAssertNotNil(NoteBlocks.embeddedPart(of: body, subpath: "Learning C#"))
        XCTAssertNotNil(NoteBlocks.embeddedPart(of: body, subpath: "Ratio a b c d"))
        XCTAssertNil(NoteBlocks.embeddedPart(of: body, subpath: "Ratio a b c e"))
    }

    // MARK: Callouts

    func testACalloutIndentedUpToThreeSpacesIsACallout() throws {
        let header = try XCTUnwrap(MarkdownQuoteSyntax.calloutHeader(in: "  > [!note] Title"))
        XCTAssertEqual(header.title, "Title")
        XCTAssertNil(MarkdownQuoteSyntax.calloutHeader(in: "    > [!note] Title"), "Four spaces is indented code.")
        let blocks = NotePreviewDocument.blocks(from: "   > [!tip] Tip\n   > body")
        let found = try XCTUnwrap(callout(in: blocks))
        XCTAssertEqual(found.type, "tip")
        XCTAssertEqual(found.body, [.markdown("body")])
    }

    /// As in Obsidian, a callout's type may be any words in any language.
    func testACalloutsTypeMayBeAnyWords() throws {
        for (written, type, title) in [("My type", "my-type", "My type"), ("Définition", "définition", "Définition"), ("重要", "重要", "重要"),
                                       ("tip-box|wide", "tip-box", "Tip box")] {
            let line = "> [!\(written)]"
            let header = try XCTUnwrap(MarkdownQuoteSyntax.calloutHeader(in: line), written)
            XCTAssertEqual(header.type, type)
            XCTAssertEqual(header.title, title)
            let spans = MarkdownStyleScanner.spans(in: line as NSString, range: NSRange(location: 0, length: 0))
            XCTAssertTrue(spans.contains { span in span.style == .calloutTitle }, written)
        }
        XCTAssertEqual(MarkdownQuoteSyntax.calloutHeader(in: "> [!Key idea]- Folded")?.folding, .collapsed)
        for quote in ["> [![logo](logo.png)](https://example.org)", "> [!Read this](https://example.org)", "> [! ] text"] {
            XCTAssertNil(MarkdownQuoteSyntax.calloutHeader(in: quote), quote)
        }
    }

    func testACalloutInAListItemIsACallout() throws {
        let blocks = NotePreviewDocument.blocks(from: "- a\n  > [!note] Title\n  > body")
        let found = try XCTUnwrap(callout(in: blocks))
        XCTAssertEqual(found.title, "Title")
        XCTAssertEqual(found.body, [.markdown("body")])
        let nested = NotePreviewDocument.blocks(from: "1. item\n   > [!warning]\n   > careful\n\nafter")
        XCTAssertEqual(callout(in: nested)?.type, "warning")
    }

    func testLivePreviewFindsACalloutInAListItem() throws {
        let source = "- a\n    > [!note] Title\n    > body\n\nafter" as NSString
        let blocks = LivePreviewBlockScanner.blocks(in: source)
        let calloutBlock = try XCTUnwrap(blocks.first { $0.kind == .callout })
        XCTAssertEqual(source.substring(with: calloutBlock.range), "    > [!note] Title\n    > body\n")
        // Cut out of its list item, read alone, the four columns would make it code; the block says how far it was indented.
        XCTAssertNil(callout(in: NotePreviewDocument.blocks(from: calloutBlock.markdown)))
        let column = NotePreviewDocument.calloutContainerColumn(ofCutOutBlock: calloutBlock.markdown)
        let found = try XCTUnwrap(callout(in: NotePreviewDocument.locatedBlocks(from: calloutBlock.markdown, calloutContainerColumn: column).map(\.block)))
        XCTAssertEqual(found.body, [.markdown("body")])
    }

    func testACalloutContinuesOverALazyLine() throws {
        let blocks = NotePreviewDocument.blocks(from: "> [!note] T\n> line one\nline two (no >)\n\nnext paragraph")
        let found = try XCTUnwrap(callout(in: blocks))
        XCTAssertEqual(found.body, [.markdown("line one\nline two (no >)")])
        let rest = blocks.dropFirst().map { "\($0)" }.joined()
        XCTAssertTrue(rest.contains("next paragraph") && !rest.contains("line two"), rest)
    }

    func testALazyLineDoesNotContinueACalloutAfterABlockOrBlankLine() throws {
        for source in ["> [!note] T\n> # Heading\nplain", "> [!note] T\n>\nplain", "> [!note] T\n> ```\n> code\n> ```\nplain", "> [!note] T\n> text\n- list"] {
            let found = try XCTUnwrap(callout(in: NotePreviewDocument.blocks(from: source)), source)
            XCTAssertFalse("\(found.body)".contains("plain") || "\(found.body)".contains("list"), source)
        }
    }

    func testLivePreviewCalloutEndsWhereReadingViewEndsIt() throws {
        let source = "> [!note] T\n> line one\nline two\n\nnext" as NSString
        let calloutBlock = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: source).first { $0.kind == .callout })
        XCTAssertEqual(source.substring(with: calloutBlock.range), "> [!note] T\n> line one\nline two\n")
    }

    // MARK: Live Preview and comments

    func testLivePreviewDrawsNothingThatSitsInAComment() {
        let calloutInComment = "%%\n> [!note] hidden\n> text\n%%\nAfter" as NSString
        XCTAssertEqual(LivePreviewBlockScanner.blocks(in: calloutInComment), [])
        let embedInComment = "%% ![[Secret]] %%\n" as NSString
        XCTAssertEqual(LivePreviewBlockScanner.blocks(in: embedInComment), [])
        let tableInComment = "%%\n| a | b |\n| - | - |\n%%\n" as NSString
        XCTAssertEqual(LivePreviewBlockScanner.blocks(in: tableInComment), [])
        let mathInComment = "%%\n$$\nx\n$$\n%%\n" as NSString
        XCTAssertEqual(LivePreviewBlockScanner.blocks(in: mathInComment), [])
    }

    func testLivePreviewStillDrawsTheBlocksAroundAComment() throws {
        let source = "%% note to self %%\n| a | b |\n| - | - |\n| 1 | 2 |\n" as NSString
        let table = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: source).first)
        XCTAssertEqual(table.kind, .table)
        XCTAssertEqual(source.substring(with: table.range), "| a | b |\n| - | - |\n| 1 | 2 |\n")
        let emojiComment = "%% 🙂 hidden ![[Secret]] %%\n![[Shown]]\n" as NSString
        let embeds = LivePreviewBlockScanner.blocks(in: emojiComment)
        XCTAssertEqual(embeds.count, 1)
        XCTAssertEqual(emojiComment.substring(with: embeds[0].range), "![[Shown]]\n", "Offsets are the note's, whatever the comment holds.")
    }

    // MARK: Embeds in list items

    func testAnEmbedAloneInAListItemIsATranscludedBlock() throws {
        for source in ["- ![[Other note]]", "1. ![[Other note]]", "  * ![[Other note#Heading]]", "- [ ] ![[Other note]]"] {
            let blocks = NotePreviewDocument.blocks(from: source)
            guard case .embed(let embed)? = blocks.first else { return XCTFail("\(source) is \(blocks)") }
            XCTAssertTrue(embed.target.hasPrefix("Other note"), source)
        }
        let scanned = LivePreviewBlockScanner.blocks(in: "- ![[Other note]]\n" as NSString)
        XCTAssertEqual(scanned.count, 1)
    }

    func testAnImageInAListItemStaysInTheItem() {
        XCTAssertEqual(NotePreviewDocument.blocks(from: "- ![[photo.png]]"), [.markdown("- ![[photo.png]]")])
        XCTAssertEqual(NotePreviewDocument.blocks(from: "- Text ![[Other note]]"), [.markdown("- Text ![[Other note]]")])
    }

    // MARK: Block identifiers

    func testEmbeddingAListItemShowsItsNestedItems() throws {
        let text = "- Parent ^id\n  - child 1\n  - child 2\n- Sibling\n"
        let block = try XCTUnwrap(NoteBlocks.block(withIdentifier: "id", in: text))
        XCTAssertEqual(block.text, "- Parent", "The block itself is the item's own line.")
        XCTAssertEqual(NoteBlocks.embeddedPart(of: text, subpath: "^id"), "- Parent ^id\n  - child 1\n  - child 2")
        XCTAssertEqual(NoteBlocks.locatedEmbeddedPart(of: text, subpath: "^id")?.location, 0)
        let childIdentifier = "- Parent\n  - child 1 ^c1\n    - grandchild\n  - child 2\n"
        XCTAssertEqual(NoteBlocks.embeddedPart(of: childIdentifier, subpath: "^c1"), "  - child 1 ^c1\n    - grandchild")
    }

    /// As in Obsidian, an `^id` alone on a line after a blank line names whatever block is above it, not a table or a list only.
    func testAnIdentifierAloneAfterABlankLineNamesTheBlockAboveIt() {
        let blocks = [("Some text\nof two lines", "a paragraph"), ("![[Plan.png]]", "a picture"), ("## Methods", "a heading"),
                      ("Methods\n---", "an underlined heading"), ("- one\n- two", "a list"), ("- one\n\n  more of one", "a list that ends with text"),
                      ("| A |\n| --- |\n| 1 |", "a table"), ("> [!note] Title\n> text", "a callout"), ("```\ncode\n```", "code"), ("$$\nx\n$$", "a formula")]
        for (block, name) in blocks {
            for blankLines in ["\n\n", "\n\n\n"] {
                let body = "Before\n\n" + block + blankLines + "^here\n\nAfter"
                XCTAssertEqual(NoteBlocks.embeddedPart(of: body, subpath: "^here"), block, name)
            }
        }
        XCTAssertNil(NoteBlocks.embeddedPart(of: "Before\n\n^here two\n\nAfter", subpath: "^here"), "Text, no identifier.")
        // Indented like the item's text it names that text, not the list.
        XCTAssertEqual(NoteBlocks.embeddedPart(of: "- one\n\n  more\n\n  ^here", subpath: "^here"), "  more")
    }

    /// Such a block is linked to by the identifier it has, and takes it along as it moves.
    func testALinkToABlockWithItsIdentifierAfterABlankLineUsesIt() throws {
        let text = "First\n\nSecond\n\n^here\n\nThird"
        let link = SectionLink.link(startingAt: 8, in: text, notePath: try VaultPath("Note.md"))
        XCTAssertEqual(link.link.subpath, "^here")
        XCTAssertNil(link.identifierEdit)
        let handleBlocks = BlockHandleEditing.blocks(in: text)
        let second = try XCTUnwrap(BlockHandleEditing.block(at: 8, in: handleBlocks))
        let move = try XCTUnwrap(BlockHandleEditing.moving(second, to: 0, in: text as NSString))
        XCTAssertEqual((text as NSString).replacingCharacters(in: move.range, with: move.replacement), "Second\n\n^here\n\nFirst\n\nThird")
    }

    func testAnIdentifierOnTheLastLineOfAQuoteOrCalloutIsFound() throws {
        let text = "> [!note] Title\n> body ^abc\n\nAfter\n"
        let block = try XCTUnwrap(NoteBlocks.block(withIdentifier: "abc", in: text))
        XCTAssertEqual(block.kind, .quote)
        XCTAssertEqual(block.text, "> [!note] Title\n> body")
        XCTAssertEqual(NoteBlocks.embeddedPart(of: text, subpath: "^abc"), "> [!note] Title\n> body")
        XCTAssertNotNil(NoteBlocks.block(withIdentifier: "q", in: "> plain quote ^q\n"))
    }

    // MARK: Reference links

    func testABlockGetsTheDefinitionsItUsesFromTheRestOfTheNote() {
        let note = "# A\nSee [the docs][1] and [other].\n\n## B\ntext\n\n[1]: https://example.com\n[Other]: https://other.example\n[unused]: https://nope.example\n    [4]: https://code.example\n"
        let definitions = ReferenceLinkDefinitions.definitions(in: note)
        XCTAssertEqual(definitions.map(\.label), ["1", "other", "unused"])
        let run = "See [the docs][1] and [other]."
        XCTAssertEqual(ReferenceLinkDefinitions.appendingDefinitions(definitions, neededBy: run),
                       run + "\n\n[1]: https://example.com\n[Other]: https://other.example")
        XCTAssertEqual(ReferenceLinkDefinitions.appendingDefinitions(definitions, neededBy: "No links."), "No links.")
        XCTAssertEqual(ReferenceLinkDefinitions.appendingDefinitions(definitions, neededBy: "[x][1]\n[1]: https://own.example"), "[x][1]\n[1]: https://own.example",
                       "A definition the block has is not added again.")
    }

    func testDefinitionsInCodeAndFootnotesAreNotReferenceDefinitions() {
        XCTAssertEqual(ReferenceLinkDefinitions.definitions(in: "```\n[1]: https://code.example\n```\n[^1]: A footnote\n"), [])
    }

    // MARK: Quoted code

    func testQuotedCodeKeepsItsHighlightsTasksAndIdentifiers() {
        let source = "> ```python\n> if a==b and c==d:\n> - [ ] task ^id\n> ```\nplain ==shown=="
        let highlighted = ReadingInlineMarking.markingHighlights(in: source)
        XCTAssertTrue(highlighted.hasPrefix("> ```python\n> if a==b and c==d:\n> - [ ] task ^id\n> ```\nplain "))
        XCTAssertTrue(highlighted.hasSuffix("\(ReadingMarkers.highlightStartMarker)shown\(ReadingMarkers.highlightEndMarker)"), "The fence ended with the quote.")
        XCTAssertEqual(ReadingInlineMarking.markingTasks(in: source), source)
        XCTAssertEqual(ReadingInlineMarking.removingBlockIdentifiers(from: source), source)
    }

    func testAFenceInAQuoteEndsWithTheQuote() {
        let source = "> ```\n> unclosed code\nafter ==x=="
        XCTAssertTrue(ReadingInlineMarking.markingHighlights(in: source).hasSuffix("\(ReadingMarkers.highlightStartMarker)x\(ReadingMarkers.highlightEndMarker)"))
        var tracker = CodeFenceTracker()
        XCTAssertTrue(tracker.isCodeLine(quotedLine: "> ```"))
        XCTAssertTrue(tracker.isCodeLine(quotedLine: ">> deeper is still code"))
        XCTAssertFalse(tracker.isCodeLine(quotedLine: "not quoted"))
        XCTAssertFalse(tracker.isInsideFence)
    }

    // MARK: Raw HTML

    func testRawHTMLIsHiddenOrMapped() {
        func prepared(_ markdown: String) -> String {
            ObsidianInlineMarkup.preparedForReading(markdown, colorsEnabled: false, paletteHexByName: [:])
        }
        XCTAssertEqual(prepared("a <!-- hidden --> b"), "a  b")
        XCTAssertEqual(NotePreviewDocument.blocks(from: "x\n<!--\nmany\nlines\n-->\ny"), [.markdown("x\n\ny")], "Over several lines it goes with the blocks in it.")
        XCTAssertEqual(prepared("line one<br>line two<br/>three<BR />four"),
                       "line one\(ReadingMarkers.lineBreakMarker)line two\(ReadingMarkers.lineBreakMarker)three\(ReadingMarkers.lineBreakMarker)four")
        XCTAssertEqual(prepared("H<sub>2</sub>O and E=mc<sup>2</sup>"), "H\u{2082}O and E=mc\u{00B2}")
        XCTAssertEqual(prepared("a<sup>text</sup>"), "atext", "Text with no raised form keeps just its characters.")
        XCTAssertEqual(prepared("<mark>hot</mark>"), "\(ReadingMarkers.highlightStartMarker)hot\(ReadingMarkers.highlightEndMarker)")
        XCTAssertEqual(prepared("<u>under</u>"), "\(ReadingMarkers.underlineStartMarker)under\(ReadingMarkers.underlineEndMarker)")
        XCTAssertEqual(prepared("press <kbd>Esc</kbd>"), "press `Esc`")
        XCTAssertEqual(prepared("| a<br>b | c |\n| - | - |"), "| a\(ReadingMarkers.lineBreakMarker)b | c |\n| - | - |")
    }

    func testRawHTMLInCodeIsLeftAlone() {
        func prepared(_ markdown: String) -> String {
            ObsidianInlineMarkup.preparedForReading(markdown, colorsEnabled: false, paletteHexByName: [:])
        }
        XCTAssertEqual(prepared("`a<br>b` and <!-- c -->"), "`a<br>b` and ")
        XCTAssertEqual(prepared("```html\n<br><!-- keep -->\n```"), "```html\n<br><!-- keep -->\n```")
    }

    /// A web link in a comment was replaced too: the text after the comment went with it, and at the end of the text Graphite quit.
    func testWhatIsWrittenInAnHTMLCommentGoesWithIt() {
        func prepared(_ markdown: String) -> String {
            ObsidianInlineMarkup.preparedForReading(markdown, colorsEnabled: false, paletteHexByName: [:])
        }
        XCTAssertEqual(prepared("a <!-- <a href=\"https://example.com\">site</a> -->"), "a ")
        XCTAssertEqual(prepared("<!-- <a href=\"https://example.com\">site</a> --> and 👩‍🔬 the rest"), " and 👩‍🔬 the rest")
        XCTAssertEqual(prepared("a <!-- <small>x</small> <br> <u>y</u> --> b"), "a  b")
        XCTAssertEqual(prepared("a <!-- see `code` --> b"), "a  b")
    }

    /// The tags between a `<!--` and a `-->` that are both only words about HTML were printed as written.
    func testACommentsMarkInCodeHidesNoTagAfterIt() {
        func prepared(_ markdown: String) -> String {
            ObsidianInlineMarkup.preparedForReading(markdown, colorsEnabled: false, paletteHexByName: [:])
        }
        let underlined = "\(ReadingMarkers.underlineStartMarker)word\(ReadingMarkers.underlineEndMarker)"
        XCTAssertEqual(prepared("`<!--` <u>word</u> `-->`"), "`<!--` \(underlined) `-->`")
        XCTAssertEqual(prepared("`<!--` <small>word</small> `-->`").contains("<small>"), false)
        XCTAssertEqual(prepared("```\n  <!--\n```\n<small>word</small>\n\n```\n-->\n```").contains("<small>"), false)
        XCTAssertEqual(prepared("An open <!-- mark.\n\n<small>word</small>\n\nAnd --> one.").contains("<small>"), false)
        XCTAssertEqual(InlineHTMLStyleTags.found(in: "<!--\n\n<small>word</small>\n\n-->").elements, [])
        XCTAssertEqual(InlineHTMLStyleTags.found(in: "text <!--\n<small>word</small>\n-->").elements, [])
    }

    /// HUNT-399: a table made smaller with HTML showed its tags in Graphite.
    func testHTMLThatSizesOrColorsTextIsMarkedNotPrinted() {
        func prepared(_ markdown: String) -> String {
            ObsidianInlineMarkup.preparedForReading(markdown, colorsEnabled: false, paletteHexByName: [:])
        }
        let scaleStart = ReadingMarkers.fontScaleStartMarker, scaleValueEnd = ReadingMarkers.colorHexEndMarker, scaleEnd = ReadingMarkers.fontScaleEndMarker
        let colorStart = ReadingMarkers.colorStartMarker, colorHexEnd = ReadingMarkers.colorHexEndMarker, colorEnd = ReadingMarkers.colorEndMarker
        XCTAssertEqual(prepared("| <span style=\"font-size:12px\">a</span> | b |\n| - | - |"), "| \(scaleStart)0.75\(scaleValueEnd)a\(scaleEnd) | b |\n| - | - |")
        XCTAssertEqual(prepared("<font size=\"1\" color=\"#FF0000\">x</font>"), "\(scaleStart)0.625\(scaleValueEnd)\(colorStart)#ff0000\(colorHexEnd)x\(colorEnd)\(scaleEnd)")
        // A colour span of the Notion importer's keeps a size given beside its colour.
        XCTAssertEqual(prepared("<span style=\"color:#e03e3e; font-size: 0.8em\">x</span>"),
                       "\(scaleStart)0.8\(scaleValueEnd)\(colorStart)#e03e3e\(colorHexEnd)x\(colorEnd)\(scaleEnd)")
        XCTAssertEqual(prepared("<span style=\"color: var(--color-red)\">themed</span> <span class=\"x\">plain</span>"), "themed plain")
        XCTAssertEqual(prepared("<div style=\"font-size: 80%\">one line</div>"), "\(scaleStart)0.8\(scaleValueEnd)one line\(scaleEnd)")
        // An unclosed tag is hidden, and a blank line closes every tag.
        XCTAssertEqual(prepared("<small>open\n\nnext</small>"), "open\n\nnext")
        // A wrapper alone on its line before a blank line is hidden, as Obsidian draws it as a section of its own.
        XCTAssertEqual(prepared("<div style=\"font-size: 80%\">\n\n| a | b |\n| - | - |\n\n</div>"), "\n\n| a | b |\n| - | - |\n\n")
        // A `<div>` opening an HTML block over several lines stays as written: Markdown is not read in it.
        XCTAssertEqual(prepared("<div>\n**Not bold**\n</div>"), "<div>\n**Not bold**\n</div>")
        XCTAssertEqual(prepared("`<small>code</small>` <small>text</small>"), "`<small>code</small>` \(scaleStart)0.833\(scaleValueEnd)text\(scaleEnd)")
        XCTAssertEqual(prepared("<pre>kept</pre> <spanner>kept</spanner>"), "<pre>kept</pre> <spanner>kept</spanner>")
    }

    // MARK: Callout fold keys

    func testCalloutsWithTheSameTypeAndTitleAreCountedInOrder() {
        let text = "> [!question]- Answer\n> one\n\n> [!question]- Answer\n> two\n\n> [!tip]- Answer\n> x\n\n> [!question]- Answer\n> three\n"
        let occurrences = CalloutFoldKeys.calloutOccurrences(in: text)
        let starts = text.components(separatedBy: "\n").reduce(into: (offsets: [Int](), location: 0)) { result, line in
            if line.hasPrefix("> [!") { result.offsets.append(result.location) }
            result.location += line.utf16.count + 1
        }.offsets
        XCTAssertEqual(starts.map { occurrences[$0] }, [0, 1, 0, 2])
        XCTAssertEqual(CalloutFoldKeys.calloutKey(type: "question", title: "Answer"), "question|Answer")
        XCTAssertEqual(CalloutFoldKeys.calloutKey(type: "question", title: "Answer", occurrence: 2), "question|Answer|2")
    }

    func testOpeningOneOfSeveralEqualCalloutsHidesTheOthersOnly() {
        let text = "> [!question]- Answer\n> one\n\n> [!question]- Answer\n> two\n"
        let expansion = [CalloutFoldKeys.calloutKey(type: "question", title: "Answer", occurrence: 1): true]
        let source = text as NSString
        XCTAssertEqual(CalloutFoldKeys.collapsedCalloutKeys(hiding: source.range(of: "one").location, in: text, calloutExpansion: expansion, device: .ipad),
                       ["question|Answer"], "The first is still folded.")
        XCTAssertEqual(CalloutFoldKeys.collapsedCalloutKeys(hiding: source.range(of: "two").location, in: text, calloutExpansion: expansion, device: .ipad),
                       [], "The second was opened.")
    }
}
