/**
 * File: EmbedMoveEditingTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The places a lifted embed can be let go, and the Markdown a move makes of it: between blocks, into
 *              and out of a list or a callout, beside another picture and out of a row of pictures.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class EmbedMoveEditingTests: XCTestCase {
    private func block(at marker: String, in text: String) throws -> HandleBlock {
        let location = (text as NSString).range(of: marker).location
        XCTAssertNotEqual(location, NSNotFound, marker)
        return try XCTUnwrap(BlockHandleEditing.block(at: location, in: BlockHandleEditing.blocks(in: text)), marker)
    }

    private func places(for moved: MovedEmbed, in text: String) -> [EmbedDropPlace] {
        EmbedMoveEditing.places(for: moved, in: BlockHandleEditing.blocks(in: text), text: text as NSString)
    }

    private func place(before marker: String, of moved: MovedEmbed, in text: String) throws -> EmbedDropPlace {
        let location = marker.isEmpty ? (text as NSString).length : (text as NSString).range(of: marker).location
        return try XCTUnwrap(places(for: moved, in: text).first { place in place.location == location }, "A place before \(marker)")
    }

    private func applying(_ edit: MarkdownTextEdit?, to text: String) throws -> String {
        let edit = try XCTUnwrap(edit)
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    private func range(of marker: String, in text: String) -> NSRange {
        (text as NSString).range(of: marker)
    }

    // MARK: Places

    func testPlacesAreBlockStartsAndTheEndButNeverTheEmbedsOwnPlaceOrTheOneAfterIt() throws {
        let text = "Intro text.\n\n![[a.png|300]]\n\nMiddle text.\n\nLast text.\n"
        let moved = MovedEmbed.block(try block(at: "![[a.png", in: text))
        let locations = places(for: moved, in: text).map(\.location)
        XCTAssertEqual(locations, [0, range(of: "Last", in: text).location, (text as NSString).length],
                       "Before the intro, before the last paragraph and at the end; not its own start nor the next block's.")
        XCTAssertTrue(places(for: moved, in: text).allSatisfy { place in place.container == .ownLine })
    }

    func testAnItemAfterAnotherItemIsAListPlaceAndTheFirstItemIsALineOfItsOwn() throws {
        let text = "![[a.png]]\n\nBefore.\n\n- one\n- two\n  - nested\n\nAfter.\n"
        let moved = MovedEmbed.block(try block(at: "![[a.png", in: text))
        XCTAssertEqual(try place(before: "- one", of: moved, in: text).container, .ownLine)
        XCTAssertEqual(try place(before: "- two", of: moved, in: text).container, .listItem(prefix: "- "))
        XCTAssertEqual(try place(before: "  - nested", of: moved, in: text).container, .listItem(prefix: "  - "))
        XCTAssertEqual(try place(before: "After", of: moved, in: text).container, .ownLine)
    }

    func testACalloutIsOnePlaceBeforeItAndNoneBetweenItsLines() throws {
        let text = "Before.\n\n![[a.png]]\n\n> [!note] Title\n> First line.\n> Second line.\n\nAfter.\n"
        let moved = MovedEmbed.block(try block(at: "![[a.png", in: text))
        XCTAssertEqual(places(for: moved, in: text).map(\.location), [0, range(of: "After", in: text).location, (text as NSString).length],
                       "Live Preview draws the callout as one view: no line could show a place between its lines.")
    }

    // MARK: Moving between blocks

    func testAPictureMovesBetweenBlocksKeepingItsTextAndBlankLines() throws {
        let text = "Intro text.\n\n![alt text|300](Photos/a b.png)\n\nMiddle text.\n\nLast text.\n"
        let moved = MovedEmbed.block(try block(at: "![alt", in: text))
        let down = try XCTUnwrap(EmbedMoveEditing.moving(moved, to: try place(before: "Last", of: moved, in: text), in: text as NSString))
        let result = try applying(down, to: text)
        XCTAssertEqual(result, "Intro text.\n\nMiddle text.\n\n![alt text|300](Photos/a b.png)\n\nLast text.\n")
        XCTAssertEqual(down.selectionAfter.location, (result as NSString).range(of: "\nLast").location,
                       "The cursor goes to the line after the embed, which stays drawn.")
        let up = EmbedMoveEditing.moving(moved, to: try place(before: "Intro", of: moved, in: text), in: text as NSString)
        XCTAssertEqual(try applying(up, to: text), "![alt text|300](Photos/a b.png)\n\nIntro text.\n\nMiddle text.\n\nLast text.\n")
    }

    func testABaseMovesWithItsFencedLinesToTheEnd() throws {
        let text = "```base\nviews:\n  - type: table\n```\n\nSome text.\n"
        let moved = MovedEmbed.block(try block(at: "```base", in: text))
        let result = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(result, "Some text.\n\n```base\nviews:\n  - type: table\n```\n")
    }

    func testLettingGoAtItsOwnPlaceChangesNothing() throws {
        let text = "One.\n\n![[a.png]]\n\nTwo.\n"
        let moved = MovedEmbed.block(try block(at: "![[a.png", in: text))
        let ownPlace = EmbedDropPlace(location: range(of: "![[a", in: text).location, container: .ownLine)
        let nextPlace = EmbedDropPlace(location: range(of: "Two", in: text).location, container: .ownLine)
        XCTAssertNil(EmbedMoveEditing.moving(moved, to: ownPlace, in: text as NSString))
        XCTAssertNil(EmbedMoveEditing.moving(moved, to: nextPlace, in: text as NSString))
    }

    // MARK: Pictures written one under another

    /// A line of a paragraph of embed lines, as the mover finds a view's block (`EmbedMoveEditing.movableBlocks`).
    private func movableBlock(at marker: String, in text: String) throws -> HandleBlock {
        let location = (text as NSString).range(of: marker).location
        let blocks = EmbedMoveEditing.movableBlocks(BlockHandleEditing.blocks(in: text), in: text as NSString)
        return try XCTUnwrap(BlockHandleEditing.block(at: location, in: blocks), marker)
    }

    func testEachLineOfAStackOfPicturesIsABlockOfItsOwnAndTextLinesStayTogether() throws {
        let text = "Intro.\n\n![[a.jpg]]\n![[b.jpg]]\nA caption line.\nAnother caption line.\n![[c.jpg|180]] ![[d.jpg|180]]\n\nAfter.\n"
        let blocks = EmbedMoveEditing.movableBlocks(BlockHandleEditing.blocks(in: text), in: text as NSString)
        XCTAssertEqual(blocks.map { block in (text as NSString).substring(with: block.range) },
                       ["Intro.", "![[a.jpg]]", "![[b.jpg]]", "A caption line.\nAnother caption line.", "![[c.jpg|180]] ![[d.jpg|180]]", "After."])
        let plain = "One line.\nTwo lines.\n\n![[a.jpg]]\n"
        XCTAssertEqual(EmbedMoveEditing.movableBlocks(BlockHandleEditing.blocks(in: plain), in: plain as NSString), BlockHandleEditing.blocks(in: plain),
                       "A paragraph without embed lines and a picture set apart by blank lines stay as they are.")
    }

    func testOnePictureOfAStackMovesAloneBetweenTheOthersWithoutBlankLines() throws {
        let text = "Intro.\n\n![[a.jpg]]\n![[b.jpg]]\n![[c.jpg]]\n![[d.jpg]]\n\nAfter.\n"
        let moved = MovedEmbed.block(try movableBlock(at: "![[c.jpg", in: text))
        XCTAssertTrue(EmbedMoveEditing.isSinglePicture(moved, in: text as NSString))
        let between = try place(before: "![[b.jpg", of: moved, in: text)
        XCTAssertEqual(between.container, .paragraphLine)
        XCTAssertEqual(try applying(EmbedMoveEditing.moving(moved, to: between, in: text as NSString), to: text),
                       "Intro.\n\n![[a.jpg]]\n![[c.jpg]]\n![[b.jpg]]\n![[d.jpg]]\n\nAfter.\n")
        XCTAssertNil(places(for: moved, in: text).first { place in place.location == self.range(of: "![[d.jpg", in: text).location },
                     "Just after itself it would stay where it is.")
        let out = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "After", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(out, "Intro.\n\n![[a.jpg]]\n![[b.jpg]]\n![[d.jpg]]\n\n![[c.jpg]]\n\nAfter.\n", "Out of the stack it stands on a line of its own.")
        let first = try place(before: "![[a.jpg", of: moved, in: text)
        XCTAssertEqual(first.container, .ownLine, "Before the stack's first line is a place between blocks.")
    }

    func testTheLastPictureOfAStackMovesUpAndAPictureSetApartJoinsAStack() throws {
        let text = "![[a.jpg]]\n![[b.jpg]]\n![[c.jpg]]"
        let last = MovedEmbed.block(try movableBlock(at: "![[c.jpg", in: text))
        XCTAssertEqual(try applying(EmbedMoveEditing.moving(last, to: try place(before: "![[b.jpg", of: last, in: text), in: text as NSString), to: text),
                       "![[a.jpg]]\n![[c.jpg]]\n![[b.jpg]]", "The note still ends without a line break.")
        let apart = "![[x.jpg|300]]\n\n![[a.jpg]]\n![[b.jpg]]\n"
        let lone = MovedEmbed.block(try movableBlock(at: "![[x.jpg", in: apart))
        XCTAssertEqual(try applying(EmbedMoveEditing.moving(lone, to: try place(before: "![[b.jpg", of: lone, in: apart), in: apart as NSString), to: apart),
                       "![[a.jpg]]\n![[x.jpg|300]]\n![[b.jpg]]\n")
    }

    func testVoiceOverMovesAPictureOfAStackOneLineAtATime() throws {
        let text = "![[a.jpg]]\n![[b.jpg]]\n![[c.jpg]]\n\nAfter.\n"
        let moved = MovedEmbed.block(try movableBlock(at: "![[a.jpg", in: text))
        let down = EmbedMoveEditing.movingPastNeighbour(moved, isDown: true, in: BlockHandleEditing.blocks(in: text), text: text as NSString)
        XCTAssertEqual(try applying(down, to: text), "![[b.jpg]]\n![[a.jpg]]\n![[c.jpg]]\n\nAfter.\n")
    }

    // MARK: Lists and callouts

    func testAnEmbedDroppedBetweenListItemsBecomesAnItemThere() throws {
        let text = "![[Lecture.pdf]]\n\n- one\n- two\n"
        let moved = MovedEmbed.block(try block(at: "![[Lecture", in: text))
        let result = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "- two", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(result, "- one\n- ![[Lecture.pdf]]\n- two\n")
    }

    /// A base's lines after the first were left at the start of their lines, which ended the item: the base was gone and
    /// its closing fence made the rest of the note code (HUNT-782).
    func testABaseDroppedBetweenListItemsKeepsItsLinesInTheItem() throws {
        for lineBreak in ["\n", "\r\n"] {
            let text = "```base\nviews:\n  - type: table\n```\n\n1. one\n2. two\n".replacingOccurrences(of: "\n", with: lineBreak)
            let moved = MovedEmbed.block(try block(at: "```base", in: text))
            let inList = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "2. two", of: moved, in: text), in: text as NSString), to: text)
            XCTAssertEqual(inList, "1. one\n2. ```base\n   views:\n     - type: table\n   ```\n2. two\n".replacingOccurrences(of: "\n", with: lineBreak))
            // Taken out again, the base is as it was.
            let item = MovedEmbed.block(try block(at: "2. ```base", in: inList))
            let out = try applying(EmbedMoveEditing.moving(item, to: try place(before: "", of: item, in: inList), in: inList as NSString), to: inList)
            XCTAssertEqual(out, "1. one\n2. two\n\n```base\nviews:\n  - type: table\n```\n".replacingOccurrences(of: "\n", with: lineBreak))
        }
    }

    func testABasesIdentifierGoesIntoTheItemWithIt() throws {
        let text = "```base\nviews:\n```\n\n^board\n\n- one\n- two\n"
        let moved = MovedEmbed.block(try block(at: "```base", in: text))
        let inList = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "- two", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(inList, "- one\n- ```base\n  views:\n  ```\n  ^board\n- two\n")
        XCTAssertEqual(NoteBlocks.block(withIdentifier: "board", in: inList)?.kind, .listItem, "After a blank line it named the whole list.")
        let edit = try XCTUnwrap(EmbedMoveEditing.moving(moved, to: try place(before: "- two", of: moved, in: text), in: text as NSString))
        let start = EmbedMoveEditing.movedLineStart(of: moved, after: edit, in: text as NSString)
        XCTAssertTrue((inList as NSString).substring(from: start).hasPrefix("- ```base"), "The line kept in place is the embed's first.")
    }

    func testAnOnlyItemsEmbedTakesTheListsIdentifierToItsOwnLine() throws {
        let text = "- ![[Tree.png]]\n\n^tree\n\nEnd\n"
        let moved = MovedEmbed.block(try block(at: "![[Tree", in: text))
        let out = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(out, "End\n\n![[Tree.png]]\n^tree\n")
    }

    func testAnItemsEmbedDroppedOutsideTheListStandsOnItsOwnLine() throws {
        let text = "- one\n- ![[Other note]]\n- three\n\nAfter.\n"
        let moved = MovedEmbed.block(try block(at: "![[Other", in: text))
        XCTAssertEqual(moved, .block(HandleBlock(kind: .listItem, range: range(of: "- ![[Other note]]", in: text))))
        let out = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "After", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(out, "- one\n- three\n\n![[Other note]]\n\nAfter.\n")
        let atEnd = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(atEnd, "- one\n- three\n\nAfter.\n\n![[Other note]]\n")
    }

    func testAnItemMovedWithinItsListKeepsItsMarkerAndTakesTheIndentationOfItsPlace() throws {
        let text = "1. one\n2. ![[a.png|200]]\n3. three\n   1. nested\n"
        let moved = MovedEmbed.block(try block(at: "![[a.png", in: text))
        let result = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "   1. nested", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(result, "1. one\n3. three\n   1. ![[a.png|200]]\n   1. nested\n")
    }

    func testACalloutsDrawnPictureIsFoundAmongWrittenOnesThatAreNotDrawn() {
        let text = """
        > [!tip] Photos
        > | Row | Photo |
        > | --- | --- |
        > | 1 | ![[near.png]] |
        > | 2 | ![[far.png]] |
        > | 3 | ![[twice.png]] |
        >
        > ![[missing.png]]
        > ![[Album/Lake.png|300]]
        > ![Hill](Album/The%20hill.png)
        > ![[twice.png]]

        """
        let pictures = EmbedMoveEditing.pictureEmbeds(inLinesOf: NSRange(location: 0, length: (text as NSString).length), in: text as NSString)
        XCTAssertEqual(pictures.count, 7)
        XCTAssertEqual(CalloutPictures.written(pictures, drawnAs: ["near.png", "lake.png", "The hill.png"]), [0, 4, 5],
                       "The table's far rows and the missing picture are not drawn.")
        XCTAssertEqual(CalloutPictures.written(pictures, drawnAs: ["lake.png", "twice.png"]), [4, nil],
                       "The one drawn could be the table's or the one below it: neither is moved by guesswork.")
        XCTAssertEqual(CalloutPictures.written(pictures, drawnAs: ["twice.png", "twice.png"]), [2, 6], "Both drawn: in the note's order.")
        XCTAssertEqual(CalloutPictures.written([], drawnAs: ["other.png"]), [nil])
    }

    func testACalloutsEmbedLineMovesOutOfTheCalloutAndStandsOnItsOwnLine() throws {
        let text = "> [!tip] Photos\n> Look at this.\n> ![[a.png|300]]\n> And this.\n\nAfter.\n"
        let calloutBlock = try block(at: "> [!tip]", in: text)
        let picture = try XCTUnwrap(EmbedMoveEditing.pictureEmbeds(onLineAt: range(of: "> ![[a", in: text).location, in: text as NSString).first)
        let moved = try XCTUnwrap(EmbedMoveEditing.movedPicture(picture, in: calloutBlock, text: text as NSString))
        XCTAssertEqual(moved, .calloutLine(range(of: "> ![[a.png|300]]", in: text)))
        let out = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "After", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(out, "> [!tip] Photos\n> Look at this.\n> And this.\n\n![[a.png|300]]\n\nAfter.\n")
        let above = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "> [!tip]", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(above, "![[a.png|300]]\n\n> [!tip] Photos\n> Look at this.\n> And this.\n\nAfter.\n", "Above the callout, out of it.")
        XCTAssertNil(EmbedMoveEditing.movedPicture(picture, in: try block(at: "After", in: text), text: text as NSString),
                     "A picture alone on its line outside a callout is its block, not a part of one.")
        let amongText = "> [!tip]\n> See ![[a.png|100]] here.\n"
        let pictureAmongText = try XCTUnwrap(EmbedMoveEditing.pictureEmbeds(inLinesOf: NSRange(location: 0, length: (amongText as NSString).length),
                                                                            in: amongText as NSString).first)
        XCTAssertNil(EmbedMoveEditing.movedPicture(pictureAmongText, in: try block(at: "> [!tip]", in: amongText), text: amongText as NSString),
                     "A picture among a callout line's words stays with them.")
    }

    // MARK: Side by side

    func testAPictureLetGoOnAnotherPicturesHalfJoinsItsLineOnThatSide() throws {
        let text = "![[a.png|300]]\n\nText between.\n\n![[b.png]]\n"
        let moved = MovedEmbed.block(try block(at: "![[b.png", in: text))
        XCTAssertTrue(EmbedMoveEditing.isSinglePicture(moved, in: text as NSString))
        let target = range(of: "![[a.png|300]]", in: text)
        let right = try applying(EmbedMoveEditing.placing(moved, beside: target, on: .right, in: text as NSString), to: text)
        XCTAssertEqual(right, "![[a.png|300]] ![[b.png]]\n\nText between.\n")
        let left = try applying(EmbedMoveEditing.placing(moved, beside: target, on: .left, in: text as NSString), to: text)
        XCTAssertEqual(left, "![[b.png]] ![[a.png|300]]\n\nText between.\n")
        XCTAssertNil(EmbedMoveEditing.placing(moved, beside: range(of: "![[b.png]]", in: text), on: .left, in: text as NSString))
    }

    func testAPictureDraggedOutOfARowStandsOnItsOwnLineAndTheRowKeepsTheOthers() throws {
        let text = "Intro.\n\n![[a.png|300]] ![[b.png]] ![[c.jpg|120]]\n\nAfter.\n"
        let row = try block(at: "![[a.png", in: text)
        let pictures = EmbedMoveEditing.pictureEmbeds(onLineAt: row.range.location, in: text as NSString)
        XCTAssertEqual(pictures.map(\.target), ["a.png", "b.png", "c.jpg"])
        let middle = try XCTUnwrap(EmbedMoveEditing.movedPicture(pictures[1], in: row, text: text as NSString))
        let below = try applying(EmbedMoveEditing.moving(middle, to: try place(before: "After", of: middle, in: text), in: text as NSString), to: text)
        XCTAssertEqual(below, "Intro.\n\n![[a.png|300]] ![[c.jpg|120]]\n\n![[b.png]]\n\nAfter.\n")
        let first = try XCTUnwrap(EmbedMoveEditing.movedPicture(pictures[0], in: row, text: text as NSString))
        let above = try applying(EmbedMoveEditing.moving(first, to: try place(before: "![[a.png", of: first, in: text), in: text as NSString), to: text)
        XCTAssertEqual(above, "Intro.\n\n![[a.png|300]]\n\n![[b.png]] ![[c.jpg|120]]\n\nAfter.\n", "Above its own row, on a line of its own.")
        let reordered = try applying(EmbedMoveEditing.placing(first, beside: pictures[2].range, on: .right, in: text as NSString), to: text)
        XCTAssertEqual(reordered, "Intro.\n\n![[b.png]] ![[c.jpg|120]] ![[a.png|300]]\n\nAfter.\n")
    }

    func testAPictureOfAListItemsRowMovesOutWithoutTheMarker() throws {
        let text = "- ![[a.png|120]] ![[b.png|120]]\n\nAfter.\n"
        let item = try block(at: "- ![[a", in: text)
        let pictures = EmbedMoveEditing.pictureEmbeds(onLineAt: item.range.location, in: text as NSString)
        let first = try XCTUnwrap(EmbedMoveEditing.movedPicture(pictures[0], in: item, text: text as NSString))
        let result = try applying(EmbedMoveEditing.moving(first, to: try place(before: "After", of: first, in: text), in: text as NSString), to: text)
        XCTAssertEqual(result, "- ![[b.png|120]]\n\n![[a.png|120]]\n\nAfter.\n")
    }

    func testARowOrAPDFIsNoSinglePicture() throws {
        let text = "![[a.png]] ![[b.png]]\n\n![[Lecture.pdf]]\n"
        XCTAssertFalse(EmbedMoveEditing.isSinglePicture(.block(try block(at: "![[a.png", in: text)), in: text as NSString))
        XCTAssertFalse(EmbedMoveEditing.isSinglePicture(.block(try block(at: "![[Lecture", in: text)), in: text as NSString))
    }

    // MARK: VoiceOver

    func testMoveUpAndDownPassOneBlockAndALineOfItsOwnPassesAListWhole() throws {
        let text = "First.\n\n![[a.png]]\n\n- one\n- two\n\nLast.\n"
        let moved = MovedEmbed.block(try block(at: "![[a.png", in: text))
        let blocks = BlockHandleEditing.blocks(in: text)
        XCTAssertEqual(try applying(EmbedMoveEditing.movingPastNeighbour(moved, isDown: false, in: blocks, text: text as NSString), to: text),
                       "![[a.png]]\n\nFirst.\n\n- one\n- two\n\nLast.\n")
        XCTAssertEqual(try applying(EmbedMoveEditing.movingPastNeighbour(moved, isDown: true, in: blocks, text: text as NSString), to: text),
                       "First.\n\n- one\n- two\n\n![[a.png]]\n\nLast.\n")
        let top = "![[a.png]]\n\nText.\n"
        XCTAssertNil(EmbedMoveEditing.movingPastNeighbour(.block(try block(at: "![[a.png", in: top)), isDown: false,
                                                          in: BlockHandleEditing.blocks(in: top), text: top as NSString))
    }

    /// The line a drop keeps in place counts from the moved embed's first line, wherever the move put it.
    func testTheMovedLineStartIsTheEmbedsFirstLineAfterEveryKindOfMove() throws {
        let text = "Intro.\n\n![[a.png|300]]\n\nMiddle.\n\n![[b.png]]\n\n```base\nviews:\n  - type: table\n```\n\n- one\n- two\n\nLast.\n"
        func linesFromStart(_ moved: MovedEmbed, _ edit: MarkdownTextEdit?) throws -> String {
            let edit = try XCTUnwrap(edit)
            let start = EmbedMoveEditing.movedLineStart(of: moved, after: edit, in: text as NSString)
            return (try applying(edit, to: text) as NSString).substring(from: start)
        }
        let picture = MovedEmbed.block(try block(at: "![[a.png", in: text))
        func moving(_ moved: MovedEmbed, before marker: String) throws -> MarkdownTextEdit? {
            EmbedMoveEditing.moving(moved, to: try place(before: marker, of: moved, in: text), in: text as NSString)
        }
        XCTAssertTrue(try linesFromStart(picture, moving(picture, before: "Last")).hasPrefix("![[a.png|300]]\n\nLast."), "Down between blocks.")
        XCTAssertTrue(try linesFromStart(picture, moving(picture, before: "- two")).hasPrefix("- ![[a.png|300]]\n- two"), "Into a list.")
        XCTAssertEqual(try linesFromStart(picture, moving(picture, before: "")), "![[a.png|300]]\n", "At the end of the note.")
        let base = MovedEmbed.block(try block(at: "```base", in: text))
        XCTAssertTrue(try linesFromStart(base, moving(base, before: "Intro")).hasPrefix("```base\nviews:\n  - type: table\n```\n\nIntro."),
                      "A base's fenced lines up to the top: its first line.")
        let joined = EmbedMoveEditing.placing(picture, beside: range(of: "![[b.png]]", in: text), on: .left, in: text as NSString)
        XCTAssertTrue(try linesFromStart(picture, joined).hasPrefix("![[a.png|300]] ![[b.png]]\n"), "Beside a picture: the joined row's line.")
    }

    func testWindowsLineEndingsAreKept() throws {
        let text = "One.\r\n\r\n![[a.png]]\r\n\r\n- x\r\n- y\r\n"
        let moved = MovedEmbed.block(try block(at: "![[a.png", in: text))
        let result = try applying(EmbedMoveEditing.moving(moved, to: try place(before: "- y", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(result, "One.\r\n\r\n- x\r\n- ![[a.png]]\r\n- y\r\n")
    }

    func testAnEmbedOutOfADeepListItemIsNoCodeAndTheCursorIsAfterIt() throws {
        let text = "Intro\n\n1. one\n    - two\n\n        ![[a.png]]\n\nEnd\n"
        let moved = MovedEmbed.block(try block(at: "![[a.png", in: text))
        let edit = try XCTUnwrap(EmbedMoveEditing.moving(moved, to: EmbedDropPlace(location: 0, container: .ownLine), in: text as NSString))
        XCTAssertTrue(try applying(edit, to: text).hasPrefix("![[a.png]]\n\nIntro\n"))
        XCTAssertEqual(edit.selectionAfter.location, ("![[a.png]]\n" as NSString).length)
    }

    /// Written at the margin, the picture ended the list, and the item's text under it became code.
    func testAPictureOfAStackLetGoAmongTheTextOfAListItemStaysInIt() throws {
        let text = "- a\n  - b\n\n    text\n\nEnd\n\n![[x.png]]\nword\n"
        let moved = MovedEmbed.block(try movableBlock(at: "![[x.png]]", in: text))
        let edit = try XCTUnwrap(EmbedMoveEditing.moving(moved, to: place(before: "    text", of: moved, in: text), in: text as NSString))
        let result = "- a\n  - b\n\n    ![[x.png]]\n\n    text\n\nEnd\n\nword\n"
        XCTAssertEqual(try applying(edit, to: text), result)
        XCTAssertEqual(edit.selectionAfter.location, range(of: "\n    text", in: result).location)
        XCTAssertEqual(EmbedMoveEditing.movedLineStart(of: moved, after: edit, in: text as NSString), range(of: "    ![[x", in: result).location)
    }

    /// Four spaces behind the marker, or on the first line of a stack at the margin, made code of the picture.
    func testAPictureOutOfTheTextOfAnItemLeavesItsIndentationThere() throws {
        let text = "- a\n- b\n\n    ![[x.png]]\n\nEnd\n\n![[y.png]]\n![[z.png]]\n"
        let moved = MovedEmbed.block(try movableBlock(at: "![[x.png]]", in: text))
        let item = try applying(EmbedMoveEditing.moving(moved, to: place(before: "- b", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(item, "- a\n- ![[x.png]]\n- b\n\nEnd\n\n![[y.png]]\n![[z.png]]\n")
        let stack = try applying(EmbedMoveEditing.moving(moved, to: place(before: "![[z", of: moved, in: text), in: text as NSString), to: text)
        XCTAssertEqual(stack, "- a\n- b\n\nEnd\n\n![[y.png]]\n![[x.png]]\n![[z.png]]\n")
    }

    // MARK: The picture a property can link to

    func testTheOnePictureALiftTakesAlong() throws {
        let text = "![[a.png|300]]\n\n![[b.png]] ![[c.png]]\n\n![[Handout.pdf]]\n\n> [!note] Photos\n> ![[d.png]]\n"
        let source = text as NSString
        XCTAssertEqual(MovedEmbed.block(try block(at: "![[a.png", in: text)).picture(in: source)?.target, "a.png")
        let rowStart = source.range(of: "![[b.png").location
        let second = source.range(of: "![[c.png]]")
        XCTAssertEqual(MovedEmbed.pictureInRow(line: NSRange(location: rowStart, length: 21), embed: second).picture(in: source)?.target, "c.png")
        XCTAssertNil(MovedEmbed.block(try block(at: "![[b.png", in: text)).picture(in: source), "A row lifted whole is no one picture.")
        XCTAssertNil(MovedEmbed.block(try block(at: "![[Handout", in: text)).picture(in: source))
        let calloutLine = source.range(of: "> ![[d.png]]")
        XCTAssertEqual(MovedEmbed.calloutLine(calloutLine).picture(in: source)?.target, "d.png")
    }
}
