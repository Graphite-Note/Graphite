/**
 * File: ReadingSelectionSourceTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Text selected in the reading view is found where the note writes it, or not at all.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class ReadingSelectionSourceTests: XCTestCase {
    /// The written text that `selected` is drawn from, in a note that is one block; `shown` is what the reading view draws,
    /// where `«` and `»` stand around the selection.
    private func written(_ shown: String, in note: String, block: NSRange? = nil, file: StaticString = #filePath, line: UInt = #line) throws -> String? {
        let parts = shown.components(separatedBy: CharacterSet(charactersIn: "«»"))
        XCTAssertEqual(parts.count, 3, "The selection is marked", file: file, line: line)
        let text = note as NSString
        let range = ReadingSelectionSource.range(of: .init(before: parts[0], selected: parts[1], after: parts[2]),
                                                 inBlock: block ?? NSRange(location: 0, length: text.length), of: text)
        return range.map(text.substring)
    }

    func testPlainWordsAreFound() throws {
        XCTAssertEqual(try written("A «lazy dog» sleeps", in: "A lazy dog sleeps"), "lazy dog")
    }

    func testMarkupInsideTheSelectionBelongsToIt() throws {
        XCTAssertEqual(try written("A «very lazy dog» sleeps", in: "A very **lazy** dog sleeps"), "very **lazy** dog")
        XCTAssertEqual(try written("See «the other note» today", in: "See [[Folder/Note|the other note]] today"), "the other note")
        XCTAssertEqual(try written("See «the site» today", in: "See [the site](https://example.com/the-site) today"), "the site")
    }

    func testTheWordsAroundTellWhichPlaceIsMeant() throws {
        let note = "One dog, two dogs, three dogs"
        XCTAssertEqual(ReadingSelectionSource.range(of: .init(before: "One dog, two ", selected: "dog", after: "s, three dogs"),
                                                    inBlock: NSRange(location: 0, length: 29), of: note as NSString), NSRange(location: 13, length: 3))
        // The first of the three is in a link's address, which is not shown.
        XCTAssertEqual(ReadingSelectionSource.range(of: .init(before: "a ", selected: "dog", after: " and a dog"),
                                                    inBlock: NSRange(location: 0, length: 33), of: "[a](dog) dog and a dog, 123456789" as NSString), NSRange(location: 9, length: 3))
    }

    func testAParagraphOfACalloutOrAListIsFoundInItsBlock() throws {
        let callout = "> [!note] A title\n> The first dog barks.\n>\n> The second dog sleeps."
        XCTAssertEqual(try written("The second «dog» sleeps.", in: callout), "dog")
        XCTAssertEqual(ReadingSelectionSource.range(of: .init(before: "The second ", selected: "dog", after: " sleeps."),
                                                    inBlock: NSRange(location: 0, length: (callout as NSString).length), of: callout as NSString)?.location,
                       (callout as NSString).range(of: "dog sleeps").location)
        let list = "- [ ] Feed the dog\n- [x] Walk the dog\n    1. Around the lake"
        XCTAssertEqual(try written("Feed the dog\nWalk the dog\nAround «the lake»", in: list), "the lake")
        XCTAssertEqual(ReadingSelectionSource.range(of: .init(before: "Feed the dog\nWalk the ", selected: "dog", after: "\nAround the lake"),
                                                    inBlock: NSRange(location: 0, length: (list as NSString).length), of: list as NSString)?.location, 34)
    }

    func testASelectionOverSeveralLinesReachesOverThem() throws {
        XCTAssertEqual(try written("First «item\nSecond» item", in: "- First item\n- Second item"), "item\n- Second")
    }

    func testCellsOfATableAreFound() throws {
        XCTAssertEqual(try written("Name\nAge\nRex\n«7»\nBella\n9", in: "| Name | Age |\n| --- | --- |\n| Rex | 7 |\n| Bella | 9 |"), "7")
    }

    /// `==Rex | 7==` would show its marks in both cells, and over two rows nothing would be written.
    func testTextOfSeveralCellsHasNoPlace() throws {
        let table = "| Name | Age |\n| --- | --- |\n| Rex | 7 |\n| Bella \\| Bo | 9 |"
        for shown in ["«Name\nAge»\nRex\n7\nBella | Bo\n9", "Name\nAge\n«Rex\n7»\nBella | Bo\n9", "Name\nAge\nRex\n«7\nBel»la | Bo\n9"] {
            XCTAssertNil(try written(shown, in: table), shown)
            XCTAssertNil(try written(shown, in: table.components(separatedBy: "\n").map { line in "> " + line }.joined(separator: "\n")), "in a callout: \(shown)")
        }
        XCTAssertNil(try written("Name\nAge\n«Rex\n7»", in: "Name | Age\n--- | ---\nRex | 7"), "Rows without outer bars")
        XCTAssertEqual(try written("Name\nAge\nRex\n7\nBel«la | B»o\n9", in: table), "la \\| B", "A bar that is a cell's text")
        XCTAssertEqual(try written("one «two | three» four", in: "one two | three four"), "two | three", "A bar in a paragraph is text")
    }

    func testEscapedCharactersAreRead() throws {
        XCTAssertEqual(try written("Costs «5*3 euros»", in: "Costs 5\\*3 euros"), "5\\*3 euros")
    }

    func testColorsCommentsAndHTMLTagsAreNotRead() throws {
        XCTAssertEqual(try written("A «red word here»", in: "A ~={#ff0000}red word=~ here"), "red word=~ here")
        XCTAssertEqual(try written("Seen «twice» and twice", in: "Seen %%twice%% twice and twice"), "twice")
        let note = "Seen <u>twice</u> and <mark class=\"twice\">twice</mark>" as NSString
        XCTAssertEqual(ReadingSelectionSource.range(of: .init(before: "Seen twice and ", selected: "twice", after: ""),
                                                    inBlock: NSRange(location: 0, length: note.length), of: note)?.location, note.range(of: "twice</mark>").location)
        XCTAssertEqual(try written("Write «<b>» here", in: "Write `<b>` here"), "<b>", "A tag in code is text")
    }

    func testAPartOfATagTakesTheWholeTag() throws {
        XCTAssertEqual(try written("About #dogs/«lazy» ones", in: "About #dogs/lazy ones"), "#dogs/lazy")
    }

    func testOnlyTheBlockShownIsSearched() throws {
        let note = "The dog\n\nThe dog" as NSString
        XCTAssertEqual(ReadingSelectionSource.range(of: .init(before: "The ", selected: "dog", after: ""), inBlock: NSRange(location: 9, length: 7), of: note),
                       NSRange(location: 13, length: 3))
    }

    func testWhatTheNoteDoesNotWriteIsNotFound() throws {
        XCTAssertNil(try written("Text of «another note»", in: "![[another note]]"), "An embed's name is not its text")
        XCTAssertNil(try written("«x»", in: "The formula $x + 1$"), "Markup is no markup in a formula")
        XCTAssertNil(try written("let «dog» = 1", in: "```swift\nlet dog = 1\n```"), "nor in a block of code")
        XCTAssertNil(try written("A « » space", in: "A  space"), "Nothing selected")
    }

    func testAPlaceThatCannotBeToldIsNone() throws {
        XCTAssertNil(try written("Quite «dog»", in: "dog cat dog"), "Neither has the words shown around it")
    }

    func testWritingSystemsAndEmojiAreFound() throws {
        XCTAssertEqual(try written("Ein «schönes 🐕‍🦺 Bild»", in: "Ein *schönes* 🐕‍🦺 Bild"), "schönes* 🐕‍🦺 Bild")
        XCTAssertEqual(try written("هذا «نص» عربي", in: "هذا **نص** عربي"), "نص")
    }
}
