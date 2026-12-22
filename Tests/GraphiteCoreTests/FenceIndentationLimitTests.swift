import XCTest
@testable import GraphiteCore

/// A fence line indented four or more columns past its container (column 0, or the content
/// of the list item holding it) is no fence, for every reader that follows fences line by
/// line, as for the index and the editor (`BUG-MDCORE-03`, decision 11 (b)).
final class FenceIndentationLimitTests: XCTestCase {
    /// Indented code followed by a heading: the indented backticks open nothing.
    private let headingAfterIndentedBackticks = "    ```\n# Heading\nbody"

    func testFoldingFoldsAHeadingAfterBackticksIndentedFourColumns() {
        let regions = NoteFolding.regions(in: headingAfterIndentedBackticks)
        XCTAssertTrue(regions.contains { region in region.kind == .heading(level: 1) })
    }

    func testFoldingFoldsAHeadingAfterBackticksFourColumnsPastTheirListItemContent() {
        let regions = NoteFolding.regions(in: "- item\n\n      ```\n# Heading\nbody")
        XCTAssertTrue(regions.contains { region in region.kind == .heading(level: 1) })
    }

    func testFoldingKeepsAFenceThreeColumnsPastItsListItemContentAsCode() {
        let regions = NoteFolding.regions(in: "- item\n     ```\n# Not a heading\nbody\n     ```")
        XCTAssertFalse(regions.contains { region in region.kind == .heading(level: 1) })
    }

    func testFootnoteReferenceAfterBackticksIndentedFourColumnsIsAReference() {
        let references = Footnotes.parse("    ```\nA claim[^source].\n\n[^source]: The book.").references
        XCTAssertEqual(references.map(\.label), ["source"])
    }

    func testReturnContinuesAListAfterBackticksIndentedFourColumns() {
        let text = "    ```\n- item" as NSString
        XCTAssertNotNil(MarkdownEditing.continuingList(in: text, selection: NSRange(location: text.length, length: 0), indentUnit: "\t"))
    }

    func testOutlineListsAHeadingAfterBackticksIndentedFourColumns() {
        XCTAssertEqual(NotePreviewDocument.outline(of: headingAfterIndentedBackticks).map(\.text), ["Heading"])
    }

    func testReadingViewDrawsATaskAfterBackticksIndentedFourColumnsAsACheckbox() {
        let marked = ReadingInlineMarking.markingTasks(in: "    ```\n- [ ] task")
        XCTAssertFalse(marked.contains("[ ]"))
    }

    func testReadingViewKeepsSoftLineBreaksAfterBackticksIndentedFourColumnsAsBreaks() {
        let prepared = ObsidianPreviewText.applyingSoftLineBreaks(to: "    ```\nfirst\nsecond")
        XCTAssertTrue(prepared.contains("first  \n"))
    }

    func testSearchSplitsSectionsAtAHeadingAfterBackticksIndentedFourColumns() {
        XCTAssertEqual(SearchContentParts.sections(of: "intro\n    ```\n# Heading\nbody").count, 2)
    }

    func testLinkCompletionSuggestsNotesAfterBackticksIndentedFourColumns() {
        let text = "    ```\n[[No" as NSString
        XCTAssertNotNil(LinkCompletion.context(in: text, cursor: text.length))
    }

    func testColorsAfterBackticksIndentedFourColumnsContinuingAParagraphAreRead() {
        XCTAssertEqual(TextColorMarkup.sections(in: "Paragraph\n    ```\n~={#ff0000}red=~" as NSString).count, 1)
    }

    func testUnlinkedMentionsAfterBackticksIndentedFourColumnsAreFound() {
        XCTAssertEqual(Mentions.unlinkedMentions(of: ["Alpha"], in: "    ```\nAlpha here").count, 1)
    }

    // MARK: A fence right after a list item's marker

    /// A list whose items open their code on the marker's line, then a heading, a link and a colour. The closing fence
    /// was read as an opening one, which made everything after it code.
    private let codeOpenedOnTheMarkersLine = "- ```js\n  let a = 1\n  ```\n1. ~~~\n   # x\n   ~~~\n   text\n\n# After\n[[Plan]] and [^1] ~={#ff0000}red=~\n\n[^1]: Why"

    func testAFenceAfterAListItemsMarkerEndsAtItsClosingFence() throws {
        let note = codeOpenedOnTheMarkersLine
        let text = note as NSString
        XCTAssertEqual(NotePreviewDocument.outline(of: note).map(\.text), ["After"])
        XCTAssertEqual(NotePreviewDocument.blocks(from: note).filter { block in if case .heading = block { true } else { false } }.count, 1)
        XCTAssertEqual(try MarkdownSemantics.parse(note).links.first?.target, "Plan")
        XCTAssertEqual(Footnotes.parse(note).references.map(\.label), ["1"])
        XCTAssertEqual(TextColorMarkup.sections(in: text).count, 1)
        for (written, context) in [("let a", MarkdownBlockContext.fencedCode), ("1. ~~~", .normal), ("# x", .fencedCode), ("text", .normal), ("# After", .normal)] {
            let location = text.range(of: written).location
            XCTAssertEqual(MarkdownStyleScanner.blockContext(atLineContaining: location, in: text), context, written)
            XCTAssertEqual(MarkdownEditing.codeQuoteDepth(lineStart: text.lineRange(for: NSRange(location: location, length: 0)).location, in: text) != nil,
                           context == .fencedCode, written)
        }
        XCTAssertEqual(NoteBlocks.blocks(in: note).map(\.kind).prefix(2), [.listItem, .listItem], "The code belongs to its item")
        XCTAssertEqual(NoteBlocks.blocks(in: note).first?.text, "- ```js\n  let a = 1\n  ```")
    }

    /// Code that shows a list with code in it: the example's own fences, four columns in, are lines of the code (HUNT-710).
    func testAFenceIndentedFourColumnsInsideCodeDoesNotCloseIt() throws {
        let note = "```\n- step\n    ```\n    ls\n    ```\n```\n\n# After\n![[Lab.pdf]] ~={#ff0000}red=~"
        let text = note as NSString
        let codeEnd = NSMaxRange(text.range(of: "```\n\n"))
        XCTAssertEqual(NotePreviewDocument.blocks(from: note).filter { block in if case .heading = block { true } else { false } }.count, 1)
        XCTAssertEqual(NoteBlocks.blocks(in: note).first?.text, "```\n- step\n    ```\n    ls\n    ```\n```")
        XCTAssertEqual(TextColorMarkup.sections(in: text).count, 1)
        for (written, context) in [("    ls", MarkdownBlockContext.fencedCode), ("# After", .normal)] {
            let location = text.range(of: written).location
            XCTAssertEqual(MarkdownStyleScanner.blockContext(atLineContaining: location, in: text), context, written)
            XCTAssertEqual(MarkdownEditing.codeQuoteDepth(lineStart: location, in: text) != nil, context == .fencedCode, written)
        }
        let codeBlock = try XCTUnwrap(MarkdownStyleScanner.spans(in: text, range: NSRange(location: 0, length: 0)).first?.fencedCodeBlock)
        XCTAssertEqual(text.substring(with: codeBlock.codeRange(in: text)), "- step\n    ```\n    ls\n    ```\n")
        XCTAssertTrue(codeBlock.contains(text.range(of: "    ls").location, in: text))
        XCTAssertFalse(codeBlock.contains(codeEnd + 1, in: text))
        let diagrams = LivePreviewBlockScanner.blocks(in: "```mermaid\ngraph\n    ```\nA --> B\n```\ntext" as NSString)
        XCTAssertEqual(diagrams.map(\.markdown), ["graph\n    ```\nA --> B"])
    }

    /// Code in a list item or a quote still ends at a closing fence level with its text.
    func testAFenceInAListItemOrAQuoteStillClosesUnderItsText() {
        for note in ["1. a\n\t- b\n\t\t```\n\t\tcode\n\t\t```\nafter", "> - a\n>     ```\n>     code\n>     ```\n> after", "- ~~~\n  code\n  ~~~\n  after"] {
            let text = note as NSString
            XCTAssertEqual(MarkdownStyleScanner.blockContext(atLineContaining: text.range(of: "code").location, in: text), .fencedCode, note)
            XCTAssertEqual(MarkdownStyleScanner.blockContext(atLineContaining: text.range(of: "after").location, in: text), .normal, note)
        }
    }

    /// A block link's blocks end at a fence indented like the one that opened the code, also where neither may be a fence.
    func testABlockAfterCodeIndentedInAnItemKeepsItsIdentifier() {
        let note = "- item\n\n      ```text\n      code\n      ```\n\nAfter ^id"
        XCTAssertEqual(NoteBlocks.block(withIdentifier: "id", in: note)?.kind, .paragraph)
    }

    func testInlineCodeAfterAListItemsMarkerOpensNoFence() {
        for item in ["- `code` text", "- ```code``` text", "-     ```", "- text ```", "- [ ] ```"] {
            XCTAssertEqual(NotePreviewDocument.outline(of: item + "\n\n# After").map(\.text), ["After"], item)
        }
    }

    func testTheThirdBacktickAfterAListItemsMarkerPutsTheClosingFenceUnderItsText() {
        func typed(_ text: String) -> String? {
            MarkdownEditing.closingCodeFence(typed: "`", in: text as NSString, selection: NSRange(location: (text as NSString).length, length: 0))
                .map { edit in (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) }
        }
        XCTAssertEqual(typed("- ``"), "- ```\n  ```")
        XCTAssertEqual(typed("> 1. ``"), "> 1. ```\n>    ```")
        XCTAssertNil(typed("text ``"))
    }
}
