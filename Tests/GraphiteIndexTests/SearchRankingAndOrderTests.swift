/**
 * File: SearchRankingAndOrderTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Notes lead attachments in search and Go to file, results sorted by name sort numbers by value, and the quick
 *              switcher finds headings by their words.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class SearchRankingAndOrderTests: XCTestCase {
    private var index: VaultIndex!

    override func setUp() async throws {
        let directory = try TemporaryVault.make(prefix: "SearchRanking", for: self).root
        index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
    }

    private func file(_ path: String, _ markdown: String? = "") throws -> IndexedFile {
        IndexedFile(path: try VaultPath(path), size: 1, modified: .now, markdown: markdown)
    }

    // MARK: Order by name

    func testNamesSortWithNumbersByValueAndAccentsBesideTheirLetters() async throws {
        try await index.update([
            try file("Note 10.md"), try file("Note 2.md"), try file("Zebra.md"), try file("Éclair.md"), try file("apple.md"), try file("Note 1.md"),
        ], generation: "test")

        let ascending = try await index.search("", sortOrder: .fileNameAscending, limit: 50).results.map(\.path.name)
        let descending = try await index.search("", sortOrder: .fileNameDescending, limit: 50).results.map(\.path.name)

        XCTAssertEqual(ascending, ["apple.md", "Éclair.md", "Note 1.md", "Note 2.md", "Note 10.md", "Zebra.md"])
        XCTAssertEqual(descending, ascending.reversed())
    }

    func testPagesOfANameSortedSearchFollowOneAnotherWithoutRepeats() async throws {
        try await index.update(try (1...120).map { number in try file("Lecture \(number).md", "word") }, generation: "test")

        var names: [String] = []
        var page = try await index.search("word", sortOrder: .fileNameAscending, limit: 50)
        names += page.results.map(\.path.name)
        while let continuation = page.continuation {
            page = try await index.search("word", sortOrder: .fileNameAscending, limit: 50, after: continuation)
            names += page.results.map(\.path.name)
        }

        XCTAssertEqual(names, (1...120).map { number in "Lecture \(number).md" })
    }

    func testTheSortKeyReadsNumbersByValue() {
        XCTAssertLessThan(VaultIndex.naturalSortKey("Lecture 2"), VaultIndex.naturalSortKey("Lecture 10"))
        XCTAssertEqual(VaultIndex.naturalSortKey("Note 007"), VaultIndex.naturalSortKey("Note 7"))
        XCTAssertLessThan(VaultIndex.naturalSortKey("éa"), VaultIndex.naturalSortKey("eb"))
    }

    // MARK: Headings in the quick switcher

    func testTheSwitcherFindsHeadingsByTheirWordsWithoutAHash() async throws {
        try await index.update([
            try file("Trip.md", "# Trip\n\n## Packing list\n\n## Budget plan\n"), try file("Work.md", "# Work\n\n## Packing the release\n\n### Plan\n"),
            try file("Other.md", "# Other\n\nPacking is only text here.\n"),
        ], generation: "test")

        let packing = try await index.quickSwitcherHeadings(for: "packing")
        let budgetPlan = try await index.quickSwitcherHeadings(for: "plan budget")

        XCTAssertEqual(Set(packing.map(\.id)), ["Trip.md#Packing list", "Work.md#Packing the release"])
        XCTAssertEqual(packing.first?.heading, "Packing list", "The shorter heading with the word at its start leads.")
        XCTAssertEqual(budgetPlan.map(\.heading), ["Budget plan"], "Every word must be in the heading, in any order.")
    }

    /// HUNT-682: SQLite's LIKE knows the capitals of ASCII letters only, and no accents.
    func testTheSwitcherFindsAHeadingWhateverItsCapitalsAndAccents() async throws {
        try await index.update([try file("Fluides.md", "# Fluides\n\n## Équation de Bernoulli\n\n## Regime laminaire\n")], generation: "test")

        for query in ["équation", "equation", "Équation bernoulli"] {
            let found = try await index.quickSwitcherHeadings(for: query)
            XCTAssertEqual(found.map(\.heading), ["Équation de Bernoulli"], query)
        }
        let withoutAccent = try await index.quickSwitcherHeadings(for: "régime")
        XCTAssertEqual(withoutAccent.map(\.heading), ["Regime laminaire"])
    }

    /// HUNT-682: the first hundred headings read were ranked, whatever they were.
    func testTheHeadingThatSaysJustTheQueryLeadsThoughManyHoldIt() async throws {
        let longHeadings = (1...150).map { number in "## Measurement \(number) with its results\n" }.joined(separator: "\n")
        try await index.update([try file("A.md", "# A\n\n" + longHeadings), try file("Z.md", "# Z\n\n## Results\n")], generation: "test")

        let found = try await index.quickSwitcherHeadings(for: "results")

        XCTAssertEqual(found.first?.id, "Z.md#Results")
    }

    func testAHeadingRepeatedInOneNoteIsFoundOnce() async throws {
        try await index.update([try file("Log.md", "# Log\n\n## Notes\n\ntext\n\n## Notes\n\nmore\n")], generation: "test")

        let found = try await index.quickSwitcherHeadings(for: "notes")

        XCTAssertEqual(found.map(\.id), ["Log.md#Notes"])
    }

    func testTheSwitcherSearchesNoHeadingsForOneLetterAndEscapesWildcards() async throws {
        try await index.update([try file("Notes.md", "# Notes\n\n## 100% done\n\n## Plain\n")], generation: "test")

        let oneLetter = try await index.quickSwitcherHeadings(for: "p")
        let percent = try await index.quickSwitcherHeadings(for: "0%")

        XCTAssertTrue(oneLetter.isEmpty)
        XCTAssertEqual(percent.map(\.heading), ["100% done"], "A percent sign is a letter, not a wildcard.")
    }

    // MARK: Notes before attachments

    func testGoToFileListsNotesBeforePicturesThatOnlyHoldTheLetters() async throws {
        try await index.update([
            try file("Figures/inverter 1.png", nil), try file("Figures/inverter 2.png", nil), try file("Figures/inverter 3.png", nil),
            try file("Figures/c a l l o u t.png", nil), try file("Callouts guide.md", "text"), try file("Inverter design.md", "text"),
        ], generation: "test")

        let inverter = try await index.quickSwitcherMatches(for: "inverter").map(\.path.rawValue)
        let callout = try await index.quickSwitcherMatches(for: "callout").map(\.path.rawValue)

        XCTAssertEqual(inverter.first, "Inverter design.md", "Four lines of pictures did not lead the note before.")
        XCTAssertEqual(Array(inverter.dropFirst()).sorted(), ["Figures/inverter 1.png", "Figures/inverter 2.png", "Figures/inverter 3.png"])
        XCTAssertEqual(callout.first, "Callouts guide.md")
    }

    /// "physics lecture 1" found nothing unless the slash was typed too; Obsidian finds the note.
    func testTheSwitcherFindsANoteByItsFolderAndItsName() async throws {
        try await index.update([
            try file("Physics/Lecture 1.md", "text"), try file("History/Lecture 1.md", "text"), try file("Physics lecture 1 summary.md", "text"),
            try file("Physics/Plots/lecture 1.png", nil), try file("Pharmacy/Yearly sick lecture 1.md", "text"),
        ], generation: "test")

        let matches = try await index.quickSwitcherMatches(for: "physics lec 1")
        XCTAssertEqual(matches.map(\.path.rawValue), ["Physics lecture 1 summary.md", "Physics/Lecture 1.md", "Physics/Plots/lecture 1.png"],
                       "After the name that holds every word, and never by letters scattered over the folders.")
        XCTAssertEqual(matches.dropFirst().first?.matchedRanges, [0..<3, 8..<9], "The letters of the name are marked, not the folder's.")

        let oneWord = try await index.quickSwitcherMatches(for: "physics")
        XCTAssertEqual(oneWord.map(\.path.rawValue), ["Physics lecture 1 summary.md"], "One word is looked for in names alone.")
    }

    /// Names that hold the letters inside other words filled the list, and the note meant was neither looked for nor shown.
    func testLettersScatteredInsideNamesDoNotHideTheNoteFoundWithItsFolder() async throws {
        try await index.update(try (0..<70).map { number in try file("Craft/Knitting tweed keepsakes \(number).md", "text") }
            + [file("Kitchen/Weekly review.md", "text"), file("Courses/Computer Architecture Notes.md", "text"), file("Cars/Needles.md", "text")],
                               generation: "test")

        let matches = try await index.quickSwitcherMatches(for: "kit week")
        XCTAssertEqual(matches.first?.path.rawValue, "Kitchen/Weekly review.md")
        XCTAssertEqual(matches.count, 60)

        let initials = try await index.quickSwitcherMatches(for: "ca n")
        XCTAssertEqual(initials.prefix(2).map(\.path.rawValue), ["Courses/Computer Architecture Notes.md", "Cars/Needles.md"],
                       "First letters still find a name first.")
    }

    func testSearchListsNotesWhoseNameHoldsTheWordsBeforeAttachments() async throws {
        try await index.update([
            try file("a/inverter 1.png", nil), try file("a/inverter 2.png", nil), try file("Inverter notes.md", "text"),
        ], generation: "test")

        let results = try await index.search("inverter").results.map(\.path.rawValue)

        XCTAssertEqual(results.first, "Inverter notes.md")
    }
}
