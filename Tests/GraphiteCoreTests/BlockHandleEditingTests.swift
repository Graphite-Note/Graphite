/**
 * File: BlockHandleEditingTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The block a handle acts on at each kind of line, and the Markdown a move, a copy, a deletion and a
 *              callout make of it.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class BlockHandleEditingTests: XCTestCase {
    private let lecture = """
    ---
    course: Signals
    ---
    # Sampling

    The theorem says enough samples rebuild a signal.

    - first item
      - nested item
    - second item

    ## Aliasing

    > [!note] Folding
    > High frequencies fold back.

    | f | alias |
    | --- | --- |
    | 3 | 1 |

    ---

    # Filters

    > A plain quote.
    """

    private func block(at marker: String, in text: String) throws -> HandleBlock {
        let source = text as NSString
        let location = source.range(of: marker).location
        XCTAssertNotEqual(location, NSNotFound, marker)
        return try XCTUnwrap(BlockHandleEditing.block(at: location, in: BlockHandleEditing.blocks(in: text)), marker)
    }

    private func text(of block: HandleBlock, in text: String) -> String {
        (text as NSString).substring(with: block.range)
    }

    private func applying(_ edit: MarkdownTextEdit?, to text: String) throws -> String {
        let edit = try XCTUnwrap(edit)
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    // MARK: Blocks

    func testEachKindOfLineHasItsBlock() throws {
        XCTAssertEqual(try block(at: "The theorem", in: lecture).kind, .paragraph)
        let item = try block(at: "first item", in: lecture)
        XCTAssertEqual(item.kind, .listItem)
        XCTAssertEqual(text(of: item, in: lecture), "- first item\n  - nested item", "A list item takes its nested items.")
        XCTAssertEqual(text(of: try block(at: "nested item", in: lecture), in: lecture), "  - nested item", "A nested item is its own block.")
        XCTAssertEqual(try block(at: "[!note]", in: lecture).kind, .callout)
        XCTAssertEqual(try block(at: "A plain quote", in: lecture).kind, .quote)
        XCTAssertEqual(try block(at: "| 3 |", in: lecture).kind, .table)
        XCTAssertEqual(try block(at: "---\n\n# Filters", in: lecture).kind, .rule)
        XCTAssertNil(BlockHandleEditing.block(at: 5, in: BlockHandleEditing.blocks(in: lecture)), "The frontmatter is no block.")
    }

    func testAHeadingTakesItsSectionUpToTheNextHeadingOfItsLevel() throws {
        let sampling = try block(at: "# Sampling", in: lecture)
        XCTAssertEqual(sampling.kind, .heading(level: 1))
        XCTAssertTrue(text(of: sampling, in: lecture).hasSuffix("---"), "The first heading's section runs to the next first-level heading.")
        XCTAssertFalse(text(of: sampling, in: lecture).contains("# Filters"))
        let aliasing = try block(at: "## Aliasing", in: lecture)
        XCTAssertEqual(aliasing.kind, .heading(level: 2))
        XCTAssertTrue(text(of: aliasing, in: lecture).hasPrefix("## Aliasing\n\n> [!note]"))
        XCTAssertEqual(text(of: try block(at: "# Filters", in: lecture), in: lecture), "# Filters\n\n> A plain quote.")
    }

    func testCodeAndMathAreBlocksAndAHeadingInCodeIsNot() throws {
        let note = "Intro\n\n```\n# not a heading\n```\n\n$$\nx\n$$\n"
        XCTAssertEqual(try block(at: "not a heading", in: note).kind, .code)
        XCTAssertEqual(try block(at: "x\n$$", in: note).kind, .math)
        XCTAssertFalse(BlockHandleEditing.blocks(in: note).contains { block in if case .heading = block.kind { true } else { false } })
    }

    // MARK: Moving

    func testParagraphsMoveWithTheirBlankLines() throws {
        let note = "A\n\nB\n\nC"
        let blocks = BlockHandleEditing.blocks(in: note)
        let first = try XCTUnwrap(blocks.first), last = try XCTUnwrap(blocks.last)
        XCTAssertEqual(try applying(BlockHandleEditing.moving(last, to: 0, in: note as NSString), to: note), "C\n\nA\n\nB")
        XCTAssertEqual(try applying(BlockHandleEditing.moving(first, to: (note as NSString).length, in: note as NSString), to: note), "B\n\nC\n\nA")
        XCTAssertEqual(try applying(BlockHandleEditing.moving(first, to: 6, in: note as NSString), to: note), "B\n\nA\n\nC")
        XCTAssertEqual(try applying(BlockHandleEditing.moving(last, to: 0, in: "A\n\nB\n\nC\n"), to: "A\n\nB\n\nC\n"), "C\n\nA\n\nB\n", "The note keeps its last line break.")
    }

    func testANumberedItemMovedByItsHandleCountsItsListAgain() throws {
        let note = "1. one\n2. two\n3. three\n4. four\n\nEnd\n"
        func moving(_ item: String, before place: String, in note: String) throws -> String {
            try applying(BlockHandleEditing.moving(try block(at: item, in: note), to: (note as NSString).range(of: place).location, in: note as NSString), to: note)
        }
        XCTAssertEqual(try moving("4. four", before: "2. two", in: note), "1. one\n2. four\n3. two\n4. three\n\nEnd\n")
        XCTAssertEqual(try moving("3. three", before: "1. one", in: note), "1. three\n2. one\n3. two\n4. four\n\nEnd\n")
        XCTAssertEqual(try moving("1. one", before: "4. four", in: note), "1. two\n2. three\n3. one\n4. four\n\nEnd\n", "The list still starts with 1.")
        XCTAssertEqual(try moving("2. b", before: "2. y", in: "1. a\n2. b\n3. c\n\ntext\n\n1. x\n2. y\n"), "1. a\n2. c\n\ntext\n\n1. x\n2. b\n3. y\n", "Both lists.")
        XCTAssertEqual(try moving("1. c", before: "1. a", in: "1. a\n1. b\n1. c\n"), "1. c\n1. a\n1. b\n", "Numbered alike on purpose.")
    }

    func testListItemsMoveWithoutBlankLines() throws {
        let note = "- a\n- b\n- c"
        let blocks = BlockHandleEditing.blocks(in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.moving(blocks[2], to: 0, in: note as NSString), to: note), "- c\n- a\n- b")
        XCTAssertEqual(try applying(BlockHandleEditing.moving(blocks[0], to: (note as NSString).length, in: note as NSString), to: note), "- b\n- c\n- a")
        let nested = "- a\n  - a1\n- b\n"
        let nestedBlocks = BlockHandleEditing.blocks(in: nested)
        let itemA = try XCTUnwrap(nestedBlocks.first { block in block.range.location == 0 && block.kind == .listItem })
        XCTAssertEqual(try applying(BlockHandleEditing.moving(itemA, to: (nested as NSString).length, in: nested as NSString), to: nested), "- b\n- a\n  - a1\n",
                       "An item moves with its nested items.")
    }

    /// The blank line after a list belongs to the text below it: without it that text went on with the list's last item.
    func testAListsLastItemLeavesTheBlankLineAfterTheList() throws {
        let note = "Intro\n\n- a\n- b\n- c\n\nAfter\n"
        let last = try block(at: "- c", in: note), first = try block(at: "- a", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(last, in: note as NSString), to: note), "Intro\n\n- a\n- b\n\nAfter\n")
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(first, in: note as NSString), to: note), "Intro\n\n- b\n- c\n\nAfter\n")
        XCTAssertEqual(try applying(BlockHandleEditing.moving(last, to: first.range.location, in: note as NSString), to: note),
                       "Intro\n\n- c\n- a\n- b\n\nAfter\n")
        XCTAssertEqual(try applying(BlockHandleEditing.duplicating(last, in: note as NSString), to: note), "Intro\n\n- a\n- b\n- c\n- c\n\nAfter\n")
        XCTAssertNil(BlockHandleEditing.moving(last, to: (note as NSString).range(of: "After").location, in: note as NSString), "Just after itself.")
    }

    func testABlockMovedBesideAnotherKindIsSetApartFromIt() throws {
        let note = "Intro\n\n- a\n- b\n\nAfter\n"
        let item = try block(at: "- a", in: note), paragraph = try block(at: "After", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.moving(item, to: 0, in: note as NSString), to: note), "- a\n\nIntro\n\n- b\n\nAfter\n")
        XCTAssertEqual(try applying(BlockHandleEditing.moving(item, to: (note as NSString).length, in: note as NSString), to: note), "Intro\n\n- b\n\nAfter\n\n- a\n")
        let intoList = try XCTUnwrap(BlockHandleEditing.moving(paragraph, to: (note as NSString).range(of: "- b").location, in: note as NSString))
        let moved = try applying(intoList, to: note)
        XCTAssertEqual(moved, "Intro\n\n- a\n\nAfter\n\n- b\n")
        XCTAssertTrue((moved as NSString).substring(from: intoList.selectionAfter.location).hasPrefix("After"), "The cursor goes to the moved block.")
    }

    func testAHeadingMovesWithItsSection() throws {
        let note = "# One\n\nText one.\n\n# Two\n\nText two.\n"
        let one = try block(at: "# One", in: note)
        let edit = try XCTUnwrap(BlockHandleEditing.moving(one, to: (note as NSString).length, in: note as NSString))
        XCTAssertEqual(try applying(edit, to: note), "# Two\n\nText two.\n\n# One\n\nText one.\n")
        let moved = try applying(edit, to: note) as NSString
        XCTAssertEqual(moved.substring(from: edit.selectionAfter.location).prefix(5), "# One", "The cursor goes to the moved block.")
    }

    /// Found with a real drag in an iPad simulator: a note ending in a blank line got two blank lines between
    /// its last block and the section moved after it.
    func testAMoveToTheEndKeepsOneBlankLineAndTheNotesEnding() throws {
        let note = "# A\n\nText a.\n\n## B\n\nText b.\n\n## C\n\nText c.\n\n"
        let sectionB = try block(at: "## B", in: note)
        let edit = try XCTUnwrap(BlockHandleEditing.moving(sectionB, to: (note as NSString).length, in: note as NSString))
        let moved = try applying(edit, to: note)
        XCTAssertEqual(moved, "# A\n\nText a.\n\n## C\n\nText c.\n\n## B\n\nText b.\n\n")
        XCTAssertTrue((moved as NSString).substring(from: edit.selectionAfter.location).hasPrefix("## B"), "The cursor goes to the moved section.")
    }

    func testAMoveOntoItselfOrIntoItselfChangesNothing() throws {
        let note = "# One\n\nText one.\n\n# Two"
        let one = try block(at: "# One", in: note)
        XCTAssertNil(BlockHandleEditing.moving(one, to: 0, in: note as NSString))
        XCTAssertNil(BlockHandleEditing.moving(one, to: (note as NSString).range(of: "Text one").location, in: note as NSString))
        XCTAssertNil(BlockHandleEditing.moving(one, to: (note as NSString).range(of: "# Two").location, in: note as NSString), "Just after itself.")
        let destinations = BlockHandleEditing.destinations(for: one, in: BlockHandleEditing.blocks(in: note), textLength: (note as NSString).length)
        XCTAssertEqual(destinations, [(note as NSString).range(of: "# Two").location, (note as NSString).length])
    }

    func testAMoveKeepsWindowsLineBreaks() throws {
        let note = "A\r\n\r\nB"
        let blocks = BlockHandleEditing.blocks(in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.moving(try XCTUnwrap(blocks.last), to: 0, in: note as NSString), to: note), "B\r\n\r\nA")
    }

    // MARK: Duplicating, deleting, callouts

    func testDeletingANumberedItemCountsTheItemsAfterItAgain() throws {
        let note = "Intro\n\n1. a\n2. b\n3. c\n4. d\n\nAfter\n"
        let item = try block(at: "2. b", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(item, in: note as NSString), to: note), "Intro\n\n1. a\n2. c\n3. d\n\nAfter\n")
    }

    func testDuplicatingAndDeletingKeepTheSeparation() throws {
        let note = "A\n\nB\n\nC"
        let middle = try block(at: "B", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.duplicating(middle, in: note as NSString), to: note), "A\n\nB\n\nB\n\nC")
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(middle, in: note as NSString), to: note), "A\n\nC")
        let list = "- a\n- b"
        XCTAssertEqual(try applying(BlockHandleEditing.duplicating(try block(at: "- a", in: list), in: list as NSString), to: list), "- a\n- a\n- b")
    }

    func testACopyStaysApartFromTheTextAroundIt() throws {
        let quote = "> q\n^one\nText ^two\n"
        XCTAssertEqual(try applying(BlockHandleEditing.duplicating(try block(at: "> q", in: quote), in: quote as NSString), to: quote),
                       "> q\n^one\n\n> q\n\nText ^two\n", "Without the identifier the text under the copy would go on with the quote.")
        let paragraph = "## A\nText ^one\n## B\n"
        XCTAssertEqual(try applying(BlockHandleEditing.duplicating(try block(at: "Text", in: paragraph), in: paragraph as NSString), to: paragraph),
                       "## A\nText ^one\n\nText\n## B\n")
    }

    func testTheOnlyItemOfAListTakesTheListsIdentifierAlong() throws {
        let note = "Text ^text\n\n- a\n    - b\n\n^list\n\n- x\n- y\n"
        let item = try block(at: "- a", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(item, in: note as NSString), to: note), "Text ^text\n\n- x\n- y\n")
        XCTAssertEqual(try applying(BlockHandleEditing.moving(item, to: 0, in: note as NSString), to: note),
                       "- a\n    - b\n\n^list\n\nText ^text\n\n- x\n- y\n")
        let intoList = try applying(BlockHandleEditing.moving(item, to: (note as NSString).range(of: "- y").location, in: note as NSString), to: note)
        XCTAssertTrue(intoList.contains("- x\n- a\n  ^list\n    - b\n"), intoList)
        XCTAssertEqual(NoteBlocks.block(withIdentifier: "list", in: intoList)?.text.hasPrefix("- a"), true, "It names the item, not the other list.")
        let twoItems = "- a\n- b\n\n^list\n"
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(try block(at: "- b", in: twoItems), in: twoItems as NSString), to: twoItems),
                       "- a\n\n^list\n", "A list with items left keeps its identifier.")
    }

    func testTwoQuotesStayTwoWhenWhatStoodBetweenThemGoes() throws {
        let note = "> one\n```\ncode\n```\n> [!tip] two\n\nEnd\n"
        let code = try block(at: "```", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(code, in: note as NSString), to: note), "> one\n\n> [!tip] two\n\nEnd\n")
        let moved = try applying(BlockHandleEditing.moving(code, to: (note as NSString).range(of: "End").location, in: note as NSString), to: note)
        XCTAssertTrue(moved.hasPrefix("> one\n\n> [!tip] two\n\n```\ncode\n```\n"), moved)
    }

    func testACalloutLeavesOutTheQuoteRightUnderIt() throws {
        let note = "Claim ^claim\n> [!tip] Other\n> text\n"
        XCTAssertEqual(try applying(BlockHandleEditing.turningIntoCallout(try block(at: "Claim", in: note), in: note as NSString), to: note),
                       "> [!note]\n> Claim ^claim\n\n> [!tip] Other\n> text\n")
    }

    func testANestedItemTakesAnIndentationThatKeepsItAnItem() throws {
        let note = "Intro\n\n- a\n    - b\n        - c\n- d\n\nAfter\n"
        let nested = try block(at: "- b", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.moving(nested, to: 0, in: note as NSString), to: note),
                       "- b\n    - c\n\nIntro\n\n- a\n- d\n\nAfter\n", "Four spaces outside a list are code.")
        XCTAssertEqual(try applying(BlockHandleEditing.moving(nested, to: (note as NSString).length, in: note as NSString), to: note),
                       "Intro\n\n- a\n- d\n\nAfter\n\n- b\n    - c\n")
    }

    /// Dropped above a deeper item, the moved one took that item and the ones after it as its own nested items.
    func testAnItemDroppedAboveADeeperOneStandsBesideIt() throws {
        func moving(_ fragment: String, before target: String, in note: String) throws -> String {
            try applying(BlockHandleEditing.moving(try block(at: fragment, in: note), to: (note as NSString).range(of: target).location, in: note as NSString), to: note)
        }
        XCTAssertEqual(try moving("- q", before: "\t- a", in: "- p\n\t- a\n\t- b\n- q\n"), "- p\n\t- q\n\t- a\n\t- b\n")
        XCTAssertEqual(try moving("- c", before: "\t- a", in: "- p\n\t- a\n\t\t- c\n\t- b\n"), "- p\n\t- c\n\t- a\n\t- b\n")
        XCTAssertEqual(try moving("- c", before: "\t- a", in: "- p\n\ttext\n\t- a\n\t\t- c\n"), "- p\n\ttext\n\t- c\n\t- a\n",
                       "As deep as it was, it would go on with the text above it.")
        XCTAssertEqual(try moving("- q", before: "\ttext", in: "- p\n\n\ttext\n- q\n"), "- p\n\n\t- q\n\n\ttext\n", "The text stays the first item's.")
        XCTAssertEqual(try moving("- c", before: "- q", in: "- p\n\t- a\n- q\n\t- c\n"), "- p\n\t- a\n\t- c\n- q\n", "Above a shallower item it keeps its depth.")
    }

    /// Markdown starts a list right under a line of text only at 1, so the items became part of that text.
    func testANumberedListRightUnderTextStartsAtOne() throws {
        let note = "Shopping:\n1. milk\n2. bread\n3. eggs\n\nEnd\n", milk = try block(at: "1. milk", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(milk, in: note as NSString), to: note), "Shopping:\n1. bread\n2. eggs\n\nEnd\n")
        XCTAssertEqual(try applying(BlockHandleEditing.moving(milk, to: 0, in: note as NSString), to: note), "1. milk\n\nShopping:\n1. bread\n2. eggs\n\nEnd\n")
        let nested = "- a\n\ttext\n\t- b\n\n5. x\n6. y\n"
        XCTAssertEqual(try applying(BlockHandleEditing.moving(try block(at: "6. y", in: nested), to: (nested as NSString).range(of: "\t- b").location, in: nested as NSString), to: nested),
                       "- a\n\ttext\n\t1. y\n\t- b\n\n5. x\n")
    }

    /// The list went on from 2 without its first item.
    func testANumberedListLeftByItsFirstItemStartsWithItsNumber() throws {
        let note = "Text\n\n1. milk\n2. bread\n3. eggs\n\nEnd\n", milk = try block(at: "1. milk", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(milk, in: note as NSString), to: note), "Text\n\n1. bread\n2. eggs\n\nEnd\n")
        XCTAssertEqual(try applying(BlockHandleEditing.moving(milk, to: 0, in: note as NSString), to: note), "1. milk\n\nText\n\n1. bread\n2. eggs\n\nEnd\n")
        let alike = "1. a\n1. b\n1. c\n\nEnd\n"
        XCTAssertEqual(try applying(BlockHandleEditing.moving(try block(at: "1. a", in: alike), to: (alike as NSString).length, in: alike as NSString), to: alike),
                       "1. b\n1. c\n\nEnd\n\n1. a\n")
    }

    /// Code written by its indentation was taken for text of a list: a nested item dropped under it became a line of that code.
    func testANestedItemDroppedUnderIndentedCodeIsAnItem() throws {
        let note = "    code\n\n- p\n\t- a\n\t\t- b\n"
        XCTAssertEqual(try applying(BlockHandleEditing.moving(try block(at: "- b", in: note), to: (note as NSString).range(of: "- p").location, in: note as NSString), to: note),
                       "    code\n\n- b\n- p\n\t- a\n")
    }

    /// The outer item's text ends the item nested in it: a paragraph dropped under that text as deep as before became code.
    func testAParagraphDroppedUnderAnOuterItemsTextIsNoCode() throws {
        let note = "- p\n    - a\n\n        text\n\n    outer\n\nEnd\n"
        XCTAssertEqual(try applying(BlockHandleEditing.moving(try block(at: "text", in: note), to: (note as NSString).range(of: "End").location, in: note as NSString), to: note),
                       "- p\n    - a\n\n    outer\n\ntext\n\nEnd\n")
    }

    /// Text right under an item that ends with code went on with the item above, once that item was gone.
    func testTextUnderAnItemThatEndsWithCodeStaysOnItsOwn() throws {
        let note = "- a\n- b\n\t```\n\tcode\n\t```\nEnd\n", item = try block(at: "- b", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(item, in: note as NSString), to: note), "- a\n\nEnd\n")
        XCTAssertEqual(try applying(BlockHandleEditing.moving(item, to: 0, in: note as NSString), to: note), "- b\n\t```\n\tcode\n\t```\n- a\n\nEnd\n")
    }

    /// An item that stood alone brought its blank line into a list whose items have none between them.
    func testAnItemFromAPlaceOfItsOwnJoinsAListWithoutABlankLine() throws {
        let note = "- alone\n\nText\n\n- a\n- b\n"
        XCTAssertEqual(try applying(BlockHandleEditing.moving(try block(at: "- alone", in: note), to: (note as NSString).range(of: "- b").location, in: note as NSString), to: note),
                       "Text\n\n- a\n- alone\n- b\n")
    }

    func testOnlyAListItemGoesBeforeANestedItem() throws {
        let note = "- a\n    - b\n- c\n\nAfter\n"
        let blocks = BlockHandleEditing.blocks(in: note), length = (note as NSString).length
        func starts(for lineText: String) throws -> [Int] {
            BlockHandleEditing.destinations(for: try block(at: lineText, in: note), in: blocks, textLength: length)
        }
        XCTAssertEqual(try starts(for: "After"), [0, (note as NSString).range(of: "- c").location, length], "Before \"b\" it would end the list, and \"b\" be code.")
        XCTAssertTrue(try starts(for: "- c").contains((note as NSString).range(of: "    - b").location))
    }

    /// The quote marks stood at the margin, which ended the list: the items after the block became code or its text.
    func testAQuoteOrCalloutMadeInAListItemStaysInIt() throws {
        let note = "- a\n\ttext\n\t- b\n\t\tmore\n\n\t\tlast\n\t- c\n", item = try block(at: "- b", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.turningIntoCallout(item, in: note as NSString), to: note),
                       "- a\n\ttext\n\t> [!note]\n\t> - b\n\t> \tmore\n\t>\n\t> \tlast\n\t- c\n")
        XCTAssertEqual(try applying(BlockHandleEditing.turningIntoQuote(item, in: note as NSString), to: note),
                       "- a\n\ttext\n\t> - b\n\t> \tmore\n\t>\n\t> \tlast\n\t- c\n", "One quote, also over a blank line.")
        let paragraph = "- a\n\n  text\n  > other\n"
        XCTAssertEqual(try applying(BlockHandleEditing.turningIntoQuote(try block(at: "text", in: paragraph), in: paragraph as NSString), to: paragraph),
                       "- a\n\n  > text\n\n  > other\n")
    }

    func testAParagraphBecomesANoteCallout() throws {
        let note = "Intro\n\nTwo lines\nof text.\n"
        let paragraph = try block(at: "Two lines", in: note)
        XCTAssertEqual(try applying(BlockHandleEditing.turningIntoCallout(paragraph, in: note as NSString), to: note),
                       "Intro\n\n> [!note]\n> Two lines\n> of text.\n")
    }

    // MARK: Block identifiers

    func testAMovedBlockKeepsItsIdentifier() throws {
        let paragraphs = "Intro\n\nClaim ^claim\n\nEnd\n"
        XCTAssertEqual(try applying(BlockHandleEditing.moving(try block(at: "Claim", in: paragraphs), to: 0, in: paragraphs as NSString), to: paragraphs),
                       "Claim ^claim\n\nIntro\n\nEnd\n")
        let list = "- a\n- b ^item\n- c\n"
        XCTAssertEqual(try applying(BlockHandleEditing.moving(try block(at: "- b", in: list), to: 0, in: list as NSString), to: list), "- b ^item\n- a\n- c\n")
        let quote = "Intro\n\n> quoted\n^quote\n\nEnd\n"
        XCTAssertEqual(try applying(BlockHandleEditing.moving(try block(at: "> quoted", in: quote), to: 0, in: quote as NSString), to: quote),
                       "> quoted\n^quote\n\nIntro\n\nEnd\n")
        let table = "Intro\n\n| a |\n| --- |\n| 1 |\n\n^table\n\nEnd\n"
        let moved = try applying(BlockHandleEditing.moving(try block(at: "| a |", in: table), to: 0, in: table as NSString), to: table)
        XCTAssertEqual(moved, "| a |\n| --- |\n| 1 |\n\n^table\n\nIntro\n\nEnd\n")
        XCTAssertEqual(NoteBlocks.block(withIdentifier: "table", in: moved)?.kind, .table)
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(try block(at: "| a |", in: table), in: table as NSString), to: table), "Intro\n\nEnd\n",
                       "An identifier left behind would name the block above it.")
    }

    func testACopyOfABlockHasNoIdentifier() throws {
        let paragraph = "Claim ^claim\n\nEnd\n"
        XCTAssertEqual(try applying(BlockHandleEditing.duplicating(try block(at: "Claim", in: paragraph), in: paragraph as NSString), to: paragraph),
                       "Claim ^claim\n\nClaim\n\nEnd\n")
        let list = "- a\n    - b ^item\n- c\n"
        XCTAssertEqual(try applying(BlockHandleEditing.duplicating(try block(at: "- a", in: list), in: list as NSString), to: list),
                       "- a\n    - b ^item\n- a\n    - b\n- c\n")
    }

    func testACalloutLeavesAnIdentifierOfItsOwnLineUnderIt() throws {
        let note = "Claim\n^claim\n"
        let edited = try applying(BlockHandleEditing.turningIntoCallout(try block(at: "Claim", in: note), in: note as NSString), to: note)
        XCTAssertEqual(edited, "> [!note]\n> Claim\n^claim\n")
        XCTAssertEqual(NoteBlocks.block(withIdentifier: "claim", in: edited)?.kind, .quote)
    }

    func testAnIdentifierUnderAnEmbedMovesWithIt() throws {
        let note = "Intro\n\n![[Tree.png]]\n^tree\n\nEnd\n"
        let blocks = BlockHandleEditing.blocks(in: note)
        let embed = try XCTUnwrap(EmbedMoveEditing.movableBlocks(blocks, in: note as NSString).first { block in text(of: block, in: note).hasPrefix("![[") })
        let edit = EmbedMoveEditing.moving(.block(embed), to: EmbedDropPlace(location: 0, container: .ownLine), in: note as NSString)
        XCTAssertEqual(try applying(edit, to: note), "![[Tree.png]]\n^tree\n\nIntro\n\nEnd\n")
    }

    // MARK: Every block stays what it is

    private func moving(_ marker: String, before target: String?, in note: String) throws -> String {
        let source = note as NSString
        let destination = target.map { target in source.range(of: target).location } ?? source.length
        return try applying(BlockHandleEditing.moving(try block(at: marker, in: note), to: destination, in: source), to: note)
    }

    func testARuleOnTheFirstLineOpensNoProperties() throws {
        let note = "Intro\n\n---\n\nBody\n\n---\n\nEnd\n"
        XCTAssertEqual(try moving("Intro", before: nil, in: note), "\n---\n\nBody\n\n---\n\nEnd\n\nIntro\n",
                       "Everything down to the second rule became properties.")
        XCTAssertEqual(try moving("---", before: "Intro", in: note), "\n---\n\nIntro\n\nBody\n\n---\n\nEnd\n")
        let deleted = BlockHandleEditing.deleting(try block(at: "Intro", in: note), in: note as NSString)
        XCTAssertEqual(try applying(deleted, to: note), "\n---\n\nBody\n\n---\n\nEnd\n")
        let rule = "---\n\nBody\n"
        XCTAssertEqual(try applying(BlockHandleEditing.duplicating(try block(at: "---", in: rule), in: rule as NSString), to: rule), "\n---\n\n---\n\nBody\n")
        let single = "Intro\n\n---\n\nBody\n"
        XCTAssertEqual(try moving("Intro", before: nil, in: single), "---\n\nBody\n\nIntro\n", "One rule opens nothing.")
        let withProperties = "---\na: 1\n---\nIntro\n\n---\n\nBody\n\n---\n"
        XCTAssertEqual(try moving("Intro", before: nil, in: withProperties), "---\na: 1\n---\n---\n\nBody\n\n---\n\nIntro\n")
    }

    func testABlockTakenOutOfAListItemIsNoCode() throws {
        let note = "Intro\n\n1. one\n    - two\n\n        text of two\n\n        ```swift\n        let a = 1\n          b\n        ```\n\nEnd\n"
        XCTAssertTrue(try moving("text of two", before: "Intro", in: note).hasPrefix("text of two\n\nIntro\n"))
        XCTAssertTrue(try moving("```swift", before: "Intro", in: note).hasPrefix("```swift\nlet a = 1\n  b\n```\n\nIntro\n"))
        let code = "Intro\n\n    let a = 1\n\nEnd\n"
        XCTAssertEqual(try moving("let a", before: "Intro", in: code), "    let a = 1\n\nIntro\n\nEnd\n", "Code written by its indentation stays code.")
    }

    /// Under a list item, four columns are the item's text and no code.
    func testCodeWrittenByItsIndentationGetsFencesUnderAList() throws {
        let note = "    let a = 1\n      ```b\n\n\tlet c\n\n- one\nmore of one\n\nEnd\n"
        XCTAssertEqual(try moving("let a", before: "End", in: note), "- one\nmore of one\n\n````\nlet a = 1\n  ```b\n\nlet c\n````\n\nEnd\n")
        XCTAssertEqual(try moving("let a", before: nil, in: "    let a = 1\n\nText\n\n1. one"), "Text\n\n1. one\n\n```\nlet a = 1\n```")
        XCTAssertEqual(try moving("let a", before: "End", in: "    let a = 1\n\n- one\n\nText\n\nEnd\n"), "- one\n\nText\n\n    let a = 1\n\nEnd\n",
                       "Text at the margin ends the list, and the code stays as it was written.")
        XCTAssertEqual(try moving("let a", before: "    more", in: "    let a = 1\n\n- one\n\n    more\n"), "- one\n\n    ```\n    let a = 1\n    ```\n\n    more\n")
        XCTAssertEqual(try moving("let a", before: "End", in: "    let a = 1\r\n\r\n- one\r\n\r\nEnd\r\n"),
                       "- one\r\n\r\n```\r\nlet a = 1\r\n```\r\n\r\nEnd\r\n")
        // The one line break of the note goes out with the block.
        XCTAssertEqual(try moving("let a", before: nil, in: "    let a = 1\r\n- one"), "- one\r\n\r\n```\r\nlet a = 1\r\n```")
        XCTAssertEqual(try moving("one", before: "    let", in: "    let a = 1\r\n- one"), "- one\r\n\r\n```\r\nlet a = 1\r\n```")
    }

    /// A Windows note can hold lines another app ended with a line feed alone: only the first of them went into the callout.
    func testACalloutTakesEveryLineOfABlockWithBothKindsOfLineBreaks() throws {
        let note = "Title\r\n\r\nClaim\nsecond\r\nthird\r\n"
        XCTAssertEqual(try applying(BlockHandleEditing.turningIntoCallout(try block(at: "Claim", in: note), in: note as NSString), to: note),
                       "Title\r\n\r\n> [!note]\r\n> Claim\n> second\r\n> third\r\n")
        let quotes = "```\r\na\r\n\r\nb\r\n```\r\n"
        XCTAssertEqual(try applying(BlockHandleEditing.turningIntoCallout(try block(at: "```", in: quotes), in: quotes as NSString), to: quotes),
                       "> [!note]\r\n> ```\r\n> a\r\n>\r\n> b\r\n> ```\r\n")
    }

    /// Moved out of its list item, such code became text (its indentation was taken away).
    func testCodeByItsIndentationInAListItemStaysCodeWhereverItGoes() throws {
        let note = "- one\n\n        let a\n      let b\n\nText\n\nEnd\n"
        XCTAssertEqual(try moving("let a", before: "End", in: note), "- one\n\nText\n\n      let a\n    let b\n\nEnd\n")
        XCTAssertEqual(try moving("let a", before: "   Text", in: "- one\n\n      let a\n\n1. two\n\n   Text\n"), "- one\n\n1. two\n\n   ```\n   let a\n   ```\n\n   Text\n")
        XCTAssertEqual(try moving("let a", before: "- one", in: "- one\n\n\t\tlet a\n\nEnd\n"), "\tlet a\n\n- one\n\nEnd\n")
    }

    /// Text right under a list item's code is no text of the item, so the code after it is no text either.
    func testTextRightUnderAListItemsCodeEndsTheList() throws {
        let note = "- one\n  ```\n  x\n  ```\nText\n\n    let a = 1\n\nEnd\n"
        XCTAssertEqual(try moving("End", before: "    let", in: note), "- one\n  ```\n  x\n  ```\nText\n\nEnd\n\n    let a = 1\n")
    }

    func testCodeWrittenByItsIndentationGetsFencesWhenAListComesToStandAboveIt() throws {
        let note = "- one\n- two\n\nText\n\n    let a = 1\n\nEnd\n"
        let fenced = "```\nlet a = 1\n```\n\n"
        XCTAssertEqual(try moving("- one", before: "    let", in: note), "- two\n\nText\n\n- one\n\n\(fenced)End\n")
        XCTAssertEqual(try moving("Text", before: nil, in: note), "- one\n- two\n\n\(fenced)End\n\nText\n")
        XCTAssertEqual(try moving("Text", before: "- one", in: note), "Text\n\n- one\n- two\n\n\(fenced)End\n")
        let deleted = BlockHandleEditing.deleting(try block(at: "Text", in: note), in: note as NSString)
        XCTAssertEqual(try applying(deleted, to: note), "- one\n- two\n\n\(fenced)End\n")
        XCTAssertEqual(try moving("- two", before: "    more", in: "- one\n\n    more\n- two\n"), "- one\n\n    - two\n\n    more\n", "The text of an item is no code, and stays its text.")
    }

    func testABlockLetGoAmongTheTextOfAListItemStaysInIt() throws {
        let note = "1. one\n\n    more of one\n2. two\n\nEnd\n"
        XCTAssertEqual(try moving("End", before: "    more", in: note), "1. one\n\n    End\n\n    more of one\n2. two\n",
                       "At the margin it ended the list, and the text under it became code.")
    }

    func testNoBlockGoesBetweenAHeadingAndTheLineUnderIt() throws {
        let note = "Title\n---\n\nText\n\n---\n\nEnd\n"
        let blocks = BlockHandleEditing.blocks(in: note), source = note as NSString
        XCTAssertEqual(blocks.filter { block in block.kind == .rule }.map(\.range.location), [source.range(of: "---", options: .backwards).location])
        let destinations = BlockHandleEditing.destinations(for: try block(at: "End", in: note), in: blocks, textLength: source.length)
        XCTAssertFalse(destinations.contains(source.range(of: "---").location), "Dropped there, a block made the heading plain text.")
    }

    func testTheTextsAroundABlockThatGoesStayTwo() throws {
        let note = "Above\n```\ncode\n```\nBelow\n\nEnd\n"
        XCTAssertEqual(try moving("```", before: nil, in: note), "Above\n\nBelow\n\nEnd\n\n```\ncode\n```\n")
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(try block(at: "```", in: note), in: note as NSString), to: note), "Above\n\nBelow\n\nEnd\n")
        let rule = "Above\n$$\nx\n$$\n---\nEnd\n"
        XCTAssertEqual(try applying(BlockHandleEditing.deleting(try block(at: "$$", in: rule), in: rule as NSString), to: rule), "Above\n\n---\nEnd\n",
                       "Right under the text, the rule made a heading of it.")
    }

    func testAHeadingGoesNowhereInAListItem() throws {
        let note = "- one\n  - two\n\n    text of two\n\n- three\n\n# Title\n\nEnd\n"
        let blocks = BlockHandleEditing.blocks(in: note), source = note as NSString
        func places(for marker: String) throws -> [Int] {
            BlockHandleEditing.destinations(for: try block(at: marker, in: note), in: blocks, textLength: source.length)
        }
        let textOfTwo = source.range(of: "    text of two").location
        XCTAssertEqual(try places(for: "# Title"), [0, source.range(of: "- three").location, source.length])
        XCTAssertTrue(try places(for: "End").contains(textOfTwo), "Text goes there")
    }

    /// The two emoji share the first half of their character, and an edit that began between the halves held no text.
    func testAnEditNeverCutsAnEmojiInTwo() throws {
        let note = "🔴 one\n\n🔵 two\n"
        let edit = try XCTUnwrap(BlockHandleEditing.moving(try block(at: "🔴", in: note), to: (note as NSString).length, in: note as NSString))
        XCTAssertFalse(String(decoding: Array(edit.replacement.utf8), as: UTF8.self).contains("\u{FFFD}"))
        XCTAssertEqual(try applying(edit, to: note), "🔵 two\n\n🔴 one\n")
        let endings = "one 🔴\n\ntwo 🤴"
        let endingEdit = try XCTUnwrap(BlockHandleEditing.moving(try block(at: "one", in: endings), to: (endings as NSString).length, in: endings as NSString))
        XCTAssertFalse(String(decoding: Array(endingEdit.replacement.utf8), as: UTF8.self).contains("\u{FFFD}"))
        XCTAssertEqual(try applying(endingEdit, to: endings), "two 🤴\n\none 🔴")
    }
}
