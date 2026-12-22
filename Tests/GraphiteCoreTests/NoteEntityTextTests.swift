/**
 * File: NoteEntityTextTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: A note as the plain text the system's index gets: names, dates, properties, tables, lists, callouts,
 *              links, embeds and comments, notes with none of them, and long notes in pieces.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteCore

final class NoteEntityTextTests: XCTestCase {
    private static let english = Locale(identifier: "en_US")

    private func read(_ markdown: String, at path: String = "Note.md", maximumLength: Int = NoteEntityText.maximumLength) throws -> NoteEntityText {
        NoteEntityText.read(markdown, at: try VaultPath(path), locale: Self.english, maximumLength: maximumLength)
    }

    private func text(of markdown: String) throws -> String { try read(markdown).text }

    // MARK: Properties and tables

    func testPropertiesOfAnyNameAreReadableLines() throws {
        XCTAssertEqual(try text(of: """
            ---
            title: Washing machine
            total: 42.50
            Owner: Dana
            unit_price: 007
            betaald: true
            shop: "[[Shops/Corner shop|the corner shop]]"
            tags: [receipt, home]
            address:
              street: Long Road 1
              city: Delft
            cssclasses: wide
            empty:
            ---
            Bought on a rainy day.
            """), """
            Title: Washing machine
            Total: 42.50
            Owner: Dana
            Unit price: 007
            Betaald: true
            Shop: the corner shop
            Tags: receipt, home
            Address: Street: Long Road 1; City: Delft

            Bought on a rainy day.
            """)
    }

    func testTableRowsCarryTheirColumnNames() throws {
        XCTAssertEqual(try text(of: #"""
            Costs:

            | Item | Price | |
            |:-----|------:|---|
            | **Milk** | 1.20 | fresh |
            | [[Bread\|Rye bread]] | | |
            | a \| b | `3 * 4` | |

            After
            """#), """
            Costs:

            Item: Milk; Price: 1.20; fresh
            Item: Rye bread
            Item: a | b; Price: 3 * 4

            After
            """)
        XCTAssertEqual(try text(of: "> | Name | Age |\n> | --- | --- |\n> | Ann | 9 |\n\nEnd"), "Name: Ann; Age: 9\n\nEnd")
        XCTAssertEqual(try text(of: "| Only | Header |\n| --- | --- |"), "Only; Header")
    }

    // MARK: Text

    func testListsAndTasksKeepTheirPlacesAndStates() throws {
        XCTAssertEqual(try text(of: """
            * one
              1. nested
            - [ ] eggs
            - [x] milk ^done
            + [>] later
            """), """
            - one
              1. nested
            - [ ] eggs
            - [x] milk
            - [>] later
            """)
    }

    func testHeadingsCalloutsAndQuotes() throws {
        XCTAssertEqual(try text(of: """
            > # Quoted heading

            Setext **title**
            ===
            Intro.
            ## Second ^block
            > [!warning]- Hot *oven*
            > Use gloves.
            > > [!tip]
            > > Ask for help.
            ***
            > Plain quote
            """), """
            Quoted heading

            Setext title
            Intro.

            Second
            Warning: Hot oven
            Use gloves.
            Tip
            Ask for help.
            Plain quote
            """)
    }

    func testLinksReadAsTheirVisibleText() throws {
        XCTAssertEqual(try text(of: "See [[Cooking/Lasagne]], [[Lasagne#Oven time]], [[Lasagne#^a1b2]] and [[Lasagne.md|the recipe]]."),
                       "See Lasagne, Lasagne, Oven time, Lasagne and the recipe.")
        XCTAssertEqual(try text(of: "Read [the **manual**](https://example.com/a_(b)) or <https://example.com/x_y>."),
                       "Read the manual or https://example.com/x_y.")
    }

    func testMarkersGoAndTextStays() throws {
        XCTAssertEqual(try text(of: "A **bold _and_ italic** ~~old~~ ==🟢marked== ~={red}red=~ <u>word</u><br>next &amp; more"),
                       "A bold and italic old marked red word next & more")
        XCTAssertEqual(try text(of: "Keep snake_case_name, 2 * 3 * 4, a == b and \\*stars\\* #project/home"),
                       "Keep snake_case_name, 2 * 3 * 4, a == b and *stars* #project/home")
        XCTAssertEqual(try text(of: "Run `git *log*` where $a_1 * b_1$ costs $5"), "Run git *log* where a_1 * b_1 costs $5")
        XCTAssertEqual(try text(of: "Seen twice[^1]\n\n[^1]: By Dana\n\n^identifier"), "Seen twice\n\nBy Dana")
        XCTAssertEqual(try text(of: "أهلاً **بالعالم**\n\n# 洗濯機\n**保証**は2年"), "أهلاً بالعالم\n\n洗濯機\n保証は2年")
    }

    func testCommentsAreLeftOut() throws {
        XCTAssertEqual(try text(of: "Seen%% secret %% here\n%%\nsecret\n# secret\n%%\nand <!-- secret -->there <!-- secret\nsecret\n-->end"),
                       "Seen here\n\nand there\nend")
        XCTAssertEqual(try read("%% # secret %%\n<!-- # secret -->\nText").addedNames, [])
        XCTAssertEqual(try text(of: "| A |\n| --- |\n| b %% secret %% |"), "A: b")
    }

    func testAnEmbedIsOnlyItsName() throws {
        XCTAssertEqual(try text(of: "Top\n![[Cooking/Sauce#Steps]]\n![[Contract.pdf|the contract]] ![[photo.png|300]] ![the shop](Pictures/my%20shop.jpg)"),
                       "Top\nSauce\nthe contract (Contract.pdf) photo.png the shop (my shop.jpg)")
        XCTAssertEqual(try text(of: "![a chart](https://example.com/chart.png) ![dot](data:image/png;base64,AAAA)"), "a chart dot")
    }

    func testCodeStaysAsWrittenAndQueriesAreLeftOut() throws {
        XCTAssertEqual(try text(of: "```swift\nlet *a* = [[b]] <!-- x -->\n```\n```dataview\nLIST FROM \"Notes\"\n```\nDone"), "let *a* = [[b]] <!-- x -->\nDone")
    }

    func testNotesWithoutHeadingsAndEmptyNotes() throws {
        XCTAssertEqual(try text(of: "Just a line.\r\nAnd another.\r\n"), "Just a line.\nAnd another.")
        for empty in ["", "\n\n", "---\n---\n"] { XCTAssertEqual(try text(of: empty), "") }
        XCTAssertEqual(try text(of: "---\nnot: [closed\n---\nText"), "Text", "Properties that cannot be read are left out, not the note.")
    }

    func testALongNoteEndsAtTheLimitWithAWholeCharacter() throws {
        let family = "👨‍👩‍👧"
        let text = try read("---\nkind: long\n---\n" + String(repeating: family, count: 100), maximumLength: 60).text
        XCTAssertLessThanOrEqual(text.utf16.count, 61)
        XCTAssertTrue(text.hasPrefix("Kind: long\n\n" + family))
        XCTAssertTrue(text.hasSuffix(family))
    }

    func testLinesOfManyMarkersAreReadInTime() throws {
        let start = ContinuousClock.now
        _ = try text(of: String(repeating: "*a _b [c ~~d ", count: 1_400))
        _ = try text(of: String(repeating: "x*", count: 200_000))
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(20), "Time does not grow with the square of a line's length.")
    }

    // MARK: Names and dates

    func testTheFileNameIsAlwaysTheNameAndTheOthersAreAdded() throws {
        let note = try read("---\ntitle: Grandmother's lasagne\naliases: [Lasagna, grandmother's lasagne]\n---\n> # Quoted\n\n# LASAGNE\n## Steps", at: "Recipes/Italian/Lasagne.md")
        XCTAssertEqual(note.name, "Lasagne")
        XCTAssertEqual(note.addedNames, ["Grandmother's lasagne", "Lasagna"], "A name is added once, whatever its capitals.")
        XCTAssertEqual(note.folder, "Recipes/Italian")
        let journal = try read("## Dinner with **Ann**", at: "IMG_0412.md")
        XCTAssertEqual(journal.name, "IMG_0412")
        XCTAssertEqual(journal.addedNames, ["Dinner with Ann"])
        XCTAssertEqual(journal.folder, "")
        XCTAssertEqual(try read("---\nalias: One, Two\n---\n").addedNames, ["One", "Two"])
        XCTAssertEqual(try read("", at: "C# notes.md").name, "C# notes")
    }

    func testADateThatCanBeReadOneWayIsWrittenOut() throws {
        let full = "Tuesday, November 3, 2026"
        for name in ["2026-11-03", "Meeting 2026.11.3", "20261103", "IMG_20261103_142210", "2026_11_03 dinner"] {
            XCTAssertEqual(try read("", at: name + ".md").fileNameDates, [full], name)
        }
        XCTAssertEqual(try read("", at: "13-11-2026.md").fileNameDates, ["Friday, November 13, 2026"])
        XCTAssertEqual(try read("", at: "11.13.2026.md").fileNameDates, ["Friday, November 13, 2026"])
        XCTAssertEqual(try read("", at: "04-04-2026.md").fileNameDates, ["Saturday, April 4, 2026"])
        XCTAssertEqual(try read("", at: "2026-11-03 to 2026-11-04.md").fileNameDates, [full, "Wednesday, November 4, 2026"])
        for name in ["03-04-2026", "2026-13-40", "2026-02-30", "2026-11", "26-11-03", "120261103", "2026-11-031", "Order 99991231", "Lasagne"] {
            XCTAssertEqual(try read("", at: name + ".md").fileNameDates, [], name)
        }
        XCTAssertEqual(try read("Text", at: "2026-11-03.md").text, full + "\n\nText")
    }

    func testDatePropertiesKeepWhatIsWrittenAndAddTheFullDate() throws {
        XCTAssertEqual(try text(of: "---\nbezahlt am: 2026-11-03\nmet: 2026-11-03T14:30\ndue: [13/11/2026, 03/04/2026]\norder: 20261103\nnote: on 2026-11-03\n---\n"), """
            Bezahlt am: 2026-11-03 (Tuesday, November 3, 2026)
            Met: 2026-11-03T14:30 (Tuesday, November 3, 2026)
            Due: 13/11/2026 (Friday, November 13, 2026), 03/04/2026
            Order: 20261103
            Note: on 2026-11-03
            """)
        let german = NoteEntityText.read("---\ntag: 2026-11-03\n---\n", at: try VaultPath("a.md"), locale: Locale(identifier: "de_DE"))
        XCTAssertEqual(german.text, "Tag: 2026-11-03 (Dienstag, 3. November 2026)")
    }

    // MARK: Pieces

    func testAShortOrEmptyNoteIsOnePiece() throws {
        let note = try read("---\nowner: Dana\n---\n# Deploys\nAsk Dana.", at: "Team/Deploys.md")
        XCTAssertEqual(note.pieces(maximumLength: 1_000), [NoteEntityPiece(heading: "Deploys", text: "Deploys\nTeam\nOwner: Dana\n\nDeploys\nAsk Dana.")])
        XCTAssertEqual(try read("", at: "Empty.md").pieces(maximumLength: 100), [NoteEntityPiece(heading: nil, text: "Empty")])
    }

    func testAPieceEndsBeforeAHeading() throws {
        let filler = String(repeating: "word ", count: 12)
        let note = try read("Intro\n# One\n\(filler)\n# Two\n\(filler)\n# Three\nShort\n# Four\nShort", at: "Folder/Long.md")
        let pieces = note.pieces(maximumLength: 110)
        XCTAssertEqual(pieces.map(\.heading), [nil, "Two"])
        XCTAssertTrue(pieces[0].text.contains("Intro"))
        XCTAssertTrue(pieces[0].text.contains("One"))
        XCTAssertTrue(pieces[1].text.contains("Three\nShort"))
        XCTAssertTrue(pieces[1].text.contains("Four\nShort"))
        assertReadable(pieces, of: note, maximumLength: 110)
    }

    func testALongSectionIsSplitAtParagraphsAndRepeatsItsHeading() throws {
        let paragraphs = (1...8).map { number in "Paragraph \(number) of the long section." }
        let note = try read("# Steps\n" + paragraphs.joined(separator: "\n\n"))
        let pieces = note.pieces(maximumLength: 130)
        XCTAssertGreaterThan(pieces.count, 2)
        XCTAssertEqual(Set(pieces.map(\.heading)), ["Steps"])
        for paragraph in paragraphs { XCTAssertEqual(pieces.filter { piece in piece.text.contains(paragraph) }.count, 1, "\(paragraph) is whole, in one piece.") }
        for piece in pieces { XCTAssertTrue(piece.text.hasPrefix("Note, Steps\n\nSteps\n"), "The heading is above every part: \(piece.text)") }
        for piece in pieces { XCTAssertEqual(piece.text.components(separatedBy: "Steps").count, 3, "And there once: \(piece.text)") }
        assertReadable(pieces, of: note, maximumLength: 130)
    }

    func testALongTableRepeatsItsColumnNamesInEveryPiece() throws {
        let rows = (1...40).map { number in "| Item \(number) | \(number).50 |" }
        let note = try read("| Name | Price |\n| --- | --- |\n" + rows.joined(separator: "\n"), at: "Receipts.md")
        let pieces = note.pieces(maximumLength: 200)
        XCTAssertGreaterThan(pieces.count, 4)
        for number in 1...40 {
            XCTAssertEqual(pieces.filter { piece in piece.text.components(separatedBy: "\n").contains("Name: Item \(number); Price: \(number).50") }.count, 1)
        }
        assertReadable(pieces, of: note, maximumLength: 200)
    }

    func testAnEndlessLineIsSplitBetweenWordsOrCharacters() throws {
        let words = try read((1...60).map { number in "word\(number)" }.joined(separator: " "))
        let wordPieces = words.pieces(maximumLength: 60)
        XCTAssertEqual(wordPieces.flatMap { piece in piece.text.dropFirst("Note\n\n".count).split(separator: " ").map(String.init) }, (1...60).map { number in "word\(number)" })
        assertReadable(wordPieces, of: words, maximumLength: 60)
        let written = String(repeating: "洗濯機の保証は二年です。", count: 20)
        let japanese = try read(written)
        let japanesePieces = japanese.pieces(maximumLength: 50)
        XCTAssertEqual(japanesePieces.map { piece in String(piece.text.dropFirst("Note\n\n".count)) }.joined(), written)
        assertReadable(japanesePieces, of: japanese, maximumLength: 50)
    }

    func testLongPropertiesLeaveRoomForTheText() throws {
        let note = try read("---\nsummary: \(String(repeating: "much ", count: 200))\n---\n# Heading\n" + String(repeating: "text ", count: 100))
        let pieces = note.pieces(maximumLength: 120)
        assertReadable(pieces, of: note, maximumLength: 120)
        XCTAssertEqual(pieces.reduce(0) { count, piece in count + piece.text.components(separatedBy: "text").count - 1 }, 100)
    }

    private func assertReadable(_ pieces: [NoteEntityPiece], of note: NoteEntityText, maximumLength: Int, file: StaticString = #filePath, line: UInt = #line) {
        for piece in pieces {
            XCTAssertLessThanOrEqual(piece.text.utf16.count, maximumLength, file: file, line: line)
            XCTAssertTrue(piece.text.hasPrefix(note.name), file: file, line: line)
            if !note.folder.isEmpty { XCTAssertTrue(piece.text.contains(note.folder), file: file, line: line) }
        }
    }

    // MARK: Identifiers

    func testTheSamePathInTwoVaultsHasTwoIdentifiers() throws {
        let firstVault = UUID(), secondVault = UUID()
        let path = try VaultPath("Shopping/C# list.md")
        let first = VaultItemIdentifier(vaultIdentifier: firstVault, path: path), second = VaultItemIdentifier(vaultIdentifier: secondVault, path: path)
        XCTAssertNotEqual(first.text, second.text)
        XCTAssertEqual(first.text, "\(firstVault.uuidString)/Shopping/C# list.md", "Saved shortcuts keep this text.")
        XCTAssertEqual(VaultItemIdentifier(text: first.text), first)
        XCTAssertEqual(first.parent?.text, "\(firstVault.uuidString)/Shopping")
        let vault = VaultItemIdentifier(vaultIdentifier: firstVault, path: .root)
        XCTAssertEqual(VaultItemIdentifier(text: vault.text), vault)
        XCTAssertNil(vault.parent)
        for unreadable in ["", "List.md", "not-an-identifier/List.md", "\(firstVault.uuidString)/../List.md", firstVault.uuidString] {
            XCTAssertNil(VaultItemIdentifier(text: unreadable), unreadable)
        }
    }
}
