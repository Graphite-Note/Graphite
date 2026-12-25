/**
 * File: IndexSearchFixTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Paging, cancellation, text matching and error reporting of search and the quick switcher.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 25/12/2026
 */

import XCTest
import GRDB
@testable import GraphiteIndex
import GraphiteCore
import GraphiteTestSupport

/// Paging, cancellation, text matching and error reporting of `VaultIndex.search`, the
/// quick switcher, and tag suggestions.
final class IndexSearchFixTests: XCTestCase {
    private var directory: URL!
    private var index: VaultIndex!

    override func setUp() async throws {
        directory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
    }

    private func note(_ path: String, _ markdown: String?, modified: Double = 100) throws -> IndexedFile {
        IndexedFile(path: try VaultPath(path), size: 1, modified: Date(timeIntervalSince1970: modified), markdown: markdown)
    }

    private func paths(_ query: String) async throws -> [String] {
        try await index.search(query).results.map(\.path.rawValue).sorted()
    }

    /// Every result of a search, following continuations to the end.
    private func allPages(_ query: String, sortOrder: SearchSortOrder = .fileNameAscending, limit: Int = 50) async throws -> [String] {
        var page = try await index.search(query, sortOrder: sortOrder, limit: limit)
        var collected = page.results.map(\.path.rawValue)
        var pageCount = 1
        while let continuation = page.continuation {
            page = try await index.search(query, sortOrder: sortOrder, limit: limit, after: continuation)
            collected += page.results.map(\.path.rawValue)
            pageCount += 1
            XCTAssertLessThan(pageCount, 100, "Pages must advance.")
            if pageCount >= 100 { break }
        }
        return collected
    }

    // MARK: - Cancellation and page bounds

    func testCancelledSearchThrowsCancellationError() async throws {
        let body = String(repeating: "The quick brown fox jumps over the lazy dog again. ", count: 200)
        try await index.update(try (0..<600).map { number in try note("Bulk/Note \(number).md", body) }, generation: "bulk")
        let searchedIndex: VaultIndex = index
        let alreadyCancelled = Task {
            withUnsafeCurrentTask { task in task?.cancel() }
            return try await searchedIndex.search("line:(quick -brown)")
        }
        do {
            _ = try await alreadyCancelled.value
            XCTFail("A cancelled search must not return results.")
        } catch is CancellationError {}

        let clock = ContinuousClock()
        // Every note is a candidate and none matches, so the search checks the whole vault
        // unless cancellation stops it.
        let running = Task { try await searchedIndex.search("line:(quick -brown)") }
        try await Task.sleep(for: .milliseconds(100))
        let cancelTime = clock.now
        running.cancel()
        do {
            _ = try await running.value
            XCTFail("A search cancelled while it runs must stop.")
        } catch is CancellationError {}
        let stopDuration = clock.now - cancelTime
        // How long it takes to read the whole vault, on this machine, for comparison.
        let fullSearchStart = clock.now
        _ = try await searchedIndex.search("line:(quick -brown)")
        let fullSearchDuration = clock.now - fullSearchStart
        XCTAssertLessThan(stopDuration * 2, fullSearchDuration, "Cancelling stops the search at once, not after it has read the vault.")
        // The index is usable right away.
        let fileCount = try await index.fileCount()
        XCTAssertEqual(fileCount, 600)
    }

    func testLongSearchWithoutMatchesLeavesTheIndexToOtherLookups() async throws {
        let body = String(repeating: "The quick brown fox jumps over the lazy dog again. ", count: 200)
        try await index.update(try (0..<1_500).map { number in try note("Bulk/Note \(number).md", body) }, generation: "bulk")
        let searchedIndex: VaultIndex = index
        let clock = ContinuousClock()
        let searchStartTime = clock.now
        // Every note is a candidate and none matches, so the search reads the whole vault.
        let running = Task { try await searchedIndex.search("line:(quick -brown)") }
        try await Task.sleep(for: .milliseconds(100))
        let lookupStartTime = clock.now
        let switcherMatches = try await index.quickSwitcherMatches(for: "note 7")
        let lookupDuration = clock.now - lookupStartTime
        let page = try await running.value
        let searchDuration = clock.now - searchStartTime
        XCTAssertFalse(switcherMatches.isEmpty)
        XCTAssertTrue(page.results.isEmpty)
        XCTAssertNil(page.continuation, "An empty page is the last one.")
        XCTAssertLessThan(lookupDuration * 2, searchDuration, "The lookup must not wait for the whole search.")
    }

    func testFirstPageKeepsCheckingPastTheCandidateLimitUntilAMatch() async throws {
        var files = try (0..<(VaultIndex.maximumCheckedCandidatesPerPage + 100)).map { number in
            try note(String(format: "Bulk/Item %05d.md", number), "---\nstatus: todo\n---\nbody")
        }
        files.append(try note("Bulk/Zulu.md", "---\nstatus: done\n---\nbody"))
        for start in stride(from: 0, to: files.count, by: 1_000) {
            try await index.update(Array(files[start..<min(start + 1_000, files.count)]), generation: "bulk")
        }
        let page = try await index.search("[status:done]")
        XCTAssertEqual(page.results.map(\.path.rawValue), ["Bulk/Zulu.md"], "A page with candidates left must not come back empty.")
        XCTAssertNil(page.continuation)
    }

    func testContinuationDoesNotSkipAfterAnEarlierFileIsRemoved() async throws {
        try await index.update(try (1...60).map { number in try note(String(format: "P/Item %02d.md", number), "common text") }, generation: "bulk")
        let firstPage = try await index.search("common")
        XCTAssertEqual(firstPage.results.last?.path.rawValue, "P/Item 50.md")
        // The vault folder has no files, so the refresh removes the note from the index.
        try await index.refresh(paths: [try VaultPath("P/Item 03.md")], root: directory)
        let secondPage = try await index.search("common", after: firstPage.continuation)
        XCTAssertEqual(secondPage.results.map(\.path.rawValue), (51...60).map { number in String(format: "P/Item %02d.md", number) })
        XCTAssertNil(secondPage.continuation)
    }

    func testPagesFollowEverySortOrderWithoutGapsOrRepeats() async throws {
        // Equal names in different folders and equal times exercise the path tie-break.
        let files = try (0..<130).map { number in
            try note(String(format: "Folder %d/Item %03d.md", number % 3, number / 2), "common text", modified: Double(1_000 + number / 4))
        }
        try await index.update(files, generation: "bulk")
        for sortOrder in SearchSortOrder.allCases {
            let exact = try await allPages("common", sortOrder: sortOrder, limit: 7)
            let checked = try await allPages("line:(common text)", sortOrder: sortOrder, limit: 11)
            XCTAssertEqual(Set(exact).count, files.count, "\(sortOrder)")
            XCTAssertEqual(exact.count, files.count, "\(sortOrder)")
            XCTAssertEqual(checked, exact, "\(sortOrder)")
        }
        let newestFirst = try await allPages("common", sortOrder: .modifiedNewestFirst, limit: 9)
        let expectedNewestFirst = files.sorted { leftFile, rightFile in
            leftFile.modified != rightFile.modified ? leftFile.modified > rightFile.modified : leftFile.path.rawValue < rightFile.path.rawValue
        }.map(\.path.rawValue)
        XCTAssertEqual(newestFirst, expectedNewestFirst)
    }

    func testLimitBelowTheNameMatchesStillAdvances() async throws {
        try await index.update(try (1...25).map { number in try note(String(format: "Z/zeta %02d.md", number), "text") }, generation: "bulk")
        let firstPage = try await index.search("zeta", limit: 5)
        XCTAssertEqual(firstPage.results.count, 5)
        XCTAssertNotNil(firstPage.continuation)
        let everything = try await allPages("zeta", limit: 5)
        XCTAssertEqual(everything.count, 25)
        XCTAssertEqual(Set(everything).count, 25)
    }

    // MARK: - Words and text

    func testWordsFoldAsTheFullTextIndexFoldsThem() async throws {
        try await index.update([
            try note("Notes/Stadt.md", "Die Straße ist lang"),
            try note("Notes/Upper.md", "STRASSE upper"),
            try note("Notes/Ligature.md", "the ﬁle is here"),
            try note("Notes/Accents.md", "Crème brûlée"),
        ], generation: "test")
        let sharpS = try await paths("Straße")
        XCTAssertEqual(sharpS, ["Notes/Stadt.md"])
        let doubleS = try await paths("strasse")
        XCTAssertEqual(doubleS, ["Notes/Upper.md"])
        let ligature = try await paths("ﬁle")
        XCTAssertEqual(ligature, ["Notes/Ligature.md"])
        let prefixWithoutAccents = try await paths("CREME brul")
        XCTAssertEqual(prefixWithoutAccents, ["Notes/Accents.md"])
    }

    func testSymbolsAndEmojiAreFoundAsText() async throws {
        try await index.update([
            try note("Notes/A.md", "I am happy 🙂"),
            try note("Notes/B.md", "nothing here, it costs 5 €"),
            try note("Media/photo.jpg", nil),
        ], generation: "test")
        let emoji = try await paths("🙂")
        XCTAssertEqual(emoji, ["Notes/A.md"])
        let currency = try await paths("€")
        XCTAssertEqual(currency, ["Notes/B.md"])
        let withoutEmoji = try await paths("-🙂")
        XCTAssertEqual(withoutEmoji, ["Media/photo.jpg", "Notes/B.md"])
        let contentOnly = try await paths("content:🙂")
        XCTAssertEqual(contentOnly, ["Notes/A.md"])
    }

    func testWordsInsideTextWithoutSpacesAreFound() async throws {
        try await index.update([
            try note("Notes/Tokyo.md", "私は東京都に行く"),
            try note("Notes/Beijing.md", "我们今天去北京吃饭"),
            try note("Notes/Thai.md", "ผมชอบกินข้าวผัด"),
        ], generation: "test")
        let tokyo = try await paths("東京")
        XCTAssertEqual(tokyo, ["Notes/Tokyo.md"])
        let beijing = try await paths("北京")
        XCTAssertEqual(beijing, ["Notes/Beijing.md"])
        let eating = try await paths("吃饭")
        XCTAssertEqual(eating, ["Notes/Beijing.md"])
        let thai = try await paths("ข้าวผัด")
        XCTAssertEqual(thai, ["Notes/Thai.md"])
        let excluded = try await paths("-北京")
        XCTAssertEqual(excluded, ["Notes/Thai.md", "Notes/Tokyo.md"])
    }

    // MARK: - Regular expressions

    func testPatternsMatchingEmptyTextSkipAttachmentsAndUnreadNotes() async throws {
        try await index.update([
            try note("Notes/A.md", "text"),
            try note("Notes/Empty.md", ""),
            try note("Notes/Unread.md", nil),
            try note("Media/photo.jpg", nil),
            try note("Media/doc.pdf", nil),
        ], generation: "test")
        let anywhere = try await paths("/^$/")
        XCTAssertEqual(anywhere, ["Notes/Empty.md"])
        let inContent = try await paths("content:/^$/")
        XCTAssertEqual(inContent, ["Notes/Empty.md"])
        let checkedByLine = try await paths("line:/^$/")
        XCTAssertFalse(checkedByLine.contains("Notes/Unread.md"))
        XCTAssertFalse(checkedByLine.contains("Media/photo.jpg"))
    }

    /// HUNT-570: `^` and `$` are the ends of the line, block, section or task looked at, wherever it stands in the note.
    func testAPatternWithinALineFindsLinesFurtherDownTheNote() async throws {
        try await index.update([
            try note("Notes/Bill.md", "Groceries\nTotal: 40\nPaid"),
            try note("Notes/Other.md", "Groceries\nThe Total: 40 is wrong"),
            try note("Notes/Tasks.md", "Plan\n\n- [ ] call Ada\n- [ ] then call Bob"),
        ], generation: "test")
        let startOfLine = try await index.search("line:/^Total/")
        XCTAssertEqual(startOfLine.results.map(\.path.rawValue), ["Notes/Bill.md"])
        XCTAssertEqual(startOfLine.results.first?.matches.map(\.excerpt), ["Total: 40"])
        let endOfLine = try await paths("line:/total: 40$/")
        XCTAssertEqual(endOfLine, ["Notes/Bill.md"])
        let task = try await paths("task-todo:/^call Ada$/")
        XCTAssertEqual(task, ["Notes/Tasks.md"])
    }

    /// `^` and `$` are the ends of every line in a search without `line:` too, as in Obsidian.
    func testAPatternsAnchorsAreTheEndsOfEveryLineOfTheNote() async throws {
        try await index.update([
            try note("Notes/Bill.md", "Groceries\r\nTotal: 40\r\nPaid"),
            try note("Notes/Other.md", "Groceries\nThe Total: 40 is wrong"),
            try note("Notes/Tasks.md", "Plan\n\n- [ ] call Ada"),
        ], generation: "test")
        for query in ["/^Total/", "content:/^Total/", "/40$/", "match-case:/^Total/", "/^Total/ line:Paid"] {
            let found = try await index.search(query)
            XCTAssertEqual(found.results.map(\.path.rawValue), ["Notes/Bill.md"], query)
            XCTAssertEqual(found.results.first?.matches.first?.excerpt, "Total: 40", query)
        }
        let openTasks = try await paths(#"/^- \[ \] /"#)
        XCTAssertEqual(openTasks, ["Notes/Tasks.md"])
        let withoutTotal = try await paths("-/^Total/")
        XCTAssertEqual(withoutTotal, ["Notes/Other.md", "Notes/Tasks.md"])
    }

    /// HUNT-681: a search the word index cannot answer alone read the text of notes only, not a PDF's.
    func testThePDFsTextIsReadByEverySearchThatReadsANotesText() async throws {
        try await index.update([
            try note("Slides.pdf", "Fourier transform\n傅里叶变换"),
            try note("Board.canvas", #"{"nodes":[{"id":"card","type":"text","text":"Fourier","x":0,"y":0,"width":200,"height":60}],"edges":[]}"#),
            try note("Other.md", "Laplace"),
        ], generation: "test")
        for query in ["Fourier", "变换", "match-case:Fourier", "Fourier -line:Laplace", "line:/^Fourier/", "line:/form$/"] {
            let found = try await paths(query)
            XCTAssertEqual(found, ["Slides.pdf"], query)
        }
    }

    /// BUG-VAULT-03: a canvas has no searchable text (`PreparedFile.searchableText`), so a pattern
    /// that matches empty text finds it only by its name, as the matcher decides.
    func testPatternsMatchingEmptyTextSkipCanvases() async throws {
        let canvasText = #"{"nodes":[{"id":"card","type":"text","text":"Plan","x":0,"y":0,"width":200,"height":60}],"edges":[]}"#
        try await index.update([
            try note("Notes/A.md", "text"),
            try note("Notes/Empty.md", ""),
            try note("Boards/Plan.canvas", canvasText),
        ], generation: "test")
        let anywhere = try await paths("/^$/")
        XCTAssertEqual(anywhere, ["Notes/Empty.md"])
        let inContent = try await paths("content:/^$/")
        XCTAssertEqual(inContent, ["Notes/Empty.md"])
        let anyContent = try await paths("content:/x*/")
        XCTAssertEqual(anyContent, ["Notes/A.md", "Notes/Empty.md"])
    }

    func testInvalidRegularExpressionIsReported() async throws {
        try await index.update([try note("Notes/A.md", "text")], generation: "test")
        for query in ["/(/", "-/(/", "line:(/[a-/)", "[status:/(/]"] {
            do {
                _ = try await index.search(query)
                XCTFail("\(query) should be reported as invalid.")
            } catch let error as SearchError {
                XCTAssertEqual(error.errorDescription?.hasSuffix("is not a valid regular expression."), true, query)
            }
        }
        let valid = try await paths("/te(x|y)t/")
        XCTAssertEqual(valid, ["Notes/A.md"])
    }

    func testRunawayRegularExpressionStopsWithAnError() async throws {
        try await index.update([try note("Notes/Runaway.md", String(repeating: "a", count: 32) + "!")], generation: "test")
        let clock = ContinuousClock()
        let startTime = clock.now
        do {
            _ = try await index.search("/(a+)+$/")
            XCTFail("A pattern that backtracks without end must stop.")
        } catch let error as SearchError {
            XCTAssertEqual(error, .regularExpressionTooSlow)
        }
        XCTAssertLessThan(clock.now - startTime, HangGuard.duration)
        let fileCount = try await index.fileCount()
        XCTAssertEqual(fileCount, 1)
    }

    // MARK: - Quick switcher

    func testQuickSwitcherFindsNamesWithOtherCapitalsAndAccents() async throws {
        try await index.update([
            try note("Notes/Élan vital.md", "x"),
            try note("Notes/Über.md", "x"),
            try note("Notes/東京.md", "x"),
            try note("Notes/[draft] *star?.md", "x"),
            try note("Notes/Other.md", "---\naliases: [Ärger]\n---\nx"),
        ], generation: "test")
        for (query, expectedName) in [("élan", "Élan vital.md"), ("elan", "Élan vital.md"), ("ÉLAN", "Élan vital.md"),
                                      ("über", "Über.md"), ("uber", "Über.md"), ("東京", "東京.md"),
                                      ("[d", "[draft] *star?.md"), ("*s", "[draft] *star?.md"), ("?", "[draft] *star?.md"),
                                      ("notes/über", "Über.md")] {
            let matches = try await index.quickSwitcherMatches(for: query)
            XCTAssertEqual(matches.first?.path.name, expectedName, query)
        }
        let alias = try await index.quickSwitcherMatches(for: "ärger")
        XCTAssertEqual(alias.first?.alias, "Ärger")
        let nothing = try await index.quickSwitcherMatches(for: "zzz")
        XCTAssertTrue(nothing.isEmpty)
    }

    func testQuickSwitcherLimitedToPicturesIsNotFilledByNotesThatMatchBetter() async throws {
        var files = try (1...250).map { number in try note("Notes/course \(number).md", "x") }
        files.append(try note("Scans/a course scan.PNG", nil))
        files.append(try note("Scans/course.pdf", nil))
        try await index.update(files, generation: "test")
        let everything = try await index.quickSwitcherMatches(for: "course", limit: 200)
        XCTAssertFalse(everything.contains { $0.path.rawValue == "Scans/a course scan.PNG" }, "Without the limit on kinds, 200 better notes fill the list.")
        let pictures = try await index.quickSwitcherMatches(for: "course", limit: 200, onlyFileExtensions: DocumentKind.imageFileExtensions)
        XCTAssertEqual(pictures.map(\.path.rawValue), ["Scans/a course scan.PNG"])
        let none = try await index.quickSwitcherMatches(for: "course", onlyFileExtensions: [])
        XCTAssertTrue(none.isEmpty)
    }

    func testQuickSwitcherAcceptsAnyLimit() async throws {
        try await index.update([try note("Notes/Alpha.md", "x"), try note("Notes/Alpine.md", "x")], generation: "test")
        let negative = try await index.quickSwitcherMatches(for: "a", limit: -1)
        XCTAssertTrue(negative.isEmpty)
        let one = try await index.quickSwitcherMatches(for: "alp", limit: 1)
        XCTAssertEqual(one.count, 1)
    }

    func testQuickSwitcherCandidatePatternKeepsWhatTheMatcherAccepts() throws {
        let names = ["Élan vital", "Straße", "ǅemal", "Ωmega", "ﬁle", "Кирилл", "東京", "a-b^c]d", "x*y?z[w", "Lecture notes", "100%_done\\x", "café au lait"]
        let databaseQueue = try DatabaseQueue()
        for name in names {
            for length in 1...min(4, name.count) {
                let query = String(name.prefix(length))
                for variant in [query, query.lowercased(), query.uppercased(), FuzzyCandidatePattern.folded(query)] {
                    guard FuzzyMatcher.match(variant, in: name) != nil else { continue }
                    // SQLite's own LIKE and GLOB, so the test reads the condition as the index does.
                    let pattern = FuzzyCandidatePattern(query: variant)
                    let isKept = try databaseQueue.read { database in
                        try Bool.fetchOne(database, sql: "SELECT \(pattern.sql(on: "name")) FROM (SELECT ? AS name)",
                                          arguments: StatementArguments(pattern.arguments + [name]))
                    }
                    XCTAssertEqual(isKept, true, "\(variant) in \(name)")
                }
            }
        }
    }

    // MARK: - Tags

    func testTagsWithNonASCIICapitalsCountOnce() async throws {
        try await index.update([
            try note("A.md", "#Été"),
            try note("B.md", "#été"),
            try note("C.md", "#Été #été"),
            try note("D.md", "#lecture"),
        ], generation: "test")
        let all = try await index.tags(matching: "")
        XCTAssertEqual(all.map(\.fileCount), [3, 1])
        XCTAssertEqual(all.first?.tag.lowercased(), "été")
        for query in ["ét", "ÉT", "Été", "é"] {
            let matching = try await index.tags(matching: query)
            XCTAssertEqual(matching.map(\.fileCount), [3], query)
        }
        let none = try await index.tags(matching: "", limit: -1)
        XCTAssertTrue(none.isEmpty)
    }

    /// The Tags view and the suggestions write a tag as most notes do, whichever note was saved last.
    func testATagIsWrittenAsMostNotesWriteIt() async throws {
        let notes = [try note("A.md", "#Work #été"), try note("B.md", "#work #Été"), try note("C.md", "#work #work #WORK"), try note("D.md", "#Work #work")]
        for savedLast in notes {
            try await index.update(notes, generation: "test")
            try await index.update([savedLast], generation: "later")
            for query in ["", "wor", "é"] {
                let all = try await index.tags(matching: query)
                XCTAssertEqual(all, [TagCount(tag: "work", fileCount: 4), TagCount(tag: "été", fileCount: 2)].filter { count in
                    query.isEmpty || count.tag.contains(query)
                }, "\(savedLast.path.rawValue), \(query)")
            }
        }
    }

    /// The tags read once and filtered in memory, as suggestions use them, are what the query answers for each query.
    func testTheTagsFilteredInMemoryAreTheOnesTheQueryGives() async throws {
        try await index.update([
            try note("A.md", "#Été #course/math"),
            try note("B.md", "#été #course/physics #Lecture"),
            try note("C.md", "#Été #été #lecture #course/math"),
            try note("D.md", "#lecture #Week_1"),
        ], generation: "test")
        let all = try await index.tags(matching: "", limit: VaultIndex.maximumTagsKeptForSuggestions)
        for query in ["", "ét", "ÉT", "course", "COURSE/M", "lec", "week_", "e", "nothing"] {
            for limit in [1, 2, 30] {
                let queried = try await index.tags(matching: query, limit: limit)
                XCTAssertEqual(VaultIndex.tags(all, matching: query, limit: limit), queried, "\(query), \(limit)")
            }
        }
        XCTAssertTrue(VaultIndex.tags(all, matching: "", limit: 0).isEmpty)
    }
}
