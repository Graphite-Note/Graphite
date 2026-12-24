/**
 * File: PDFInkCopyTurnsTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The PDFs whose ink is drawn take turns: one at a time, the last one's copy let go first, and a PDF's own
 *              waiting drawings before another's.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import XCTest
import Synchronization
import GraphiteTestSupport
@testable import GraphiteUI

/// A note with eight PDFs read eight copies of them at once, each with its strokes, only to draw a picture from each
/// (Docs/Memory-and-speed-iPad-todo.md section 10).
final class PDFInkCopyTurnsTests: XCTestCase {
    private final class Log: Sendable {
        private let lines = Mutex<[String]>([])
        func add(_ line: String) { lines.withLock { lines in lines.append(line) } }
        var all: [String] { lines.withLock { lines in lines } }
    }

    private final class Copy: PDFInkCopyHolding {
        let name: String
        let log: Log
        init(_ name: String, log: Log) { self.name = name; self.log = log }
        func letGoOfTheCopyForAnotherPDF() async { log.add("\(name) let go") }
    }

    private static func draw(_ copy: Copy, in turns: PDFInkCopyTurns, for purpose: PDFInkCopyTurns.Purpose = .page) async {
        await turns.begin(copy, for: purpose)
        copy.log.add("\(copy.name) drawn")
        await turns.end(copy)
    }

    func testThePDFDrawnBeforeLetsGoOfItsCopyFirstAndOneDrawnAgainKeepsIts() async {
        let turns = PDFInkCopyTurns(), log = Log()
        let first = Copy("first", log: log), second = Copy("second", log: log)
        await Self.draw(first, in: turns)
        await Self.draw(first, in: turns)
        await Self.draw(second, in: turns)
        await Self.draw(first, in: turns)
        XCTAssertEqual(log.all, ["first drawn", "first drawn", "first let go", "second drawn", "second let go", "first drawn"])
    }

    /// The thumbnails of a long PDF, all of one renderer, kept the page a person had turned to waiting until the last was drawn.
    func testAPageOnScreenIsDrawnBeforeTheThumbnailsThatWait() async throws {
        let turns = PDFInkCopyTurns(), log = Log()
        let thumbnails = Copy("thumbnail", log: log), page = Copy("page", log: log)
        await turns.begin(thumbnails, for: .thumbnail)
        async let nextThumbnail: Void = Self.draw(thumbnails, in: turns, for: .thumbnail)
        try await waitUntil("a thumbnail waits") { await turns.waitingCount == 1 }
        async let shownPage: Void = Self.draw(page, in: turns)
        try await waitUntil("the page waits") { await turns.waitingCount == 2 }
        await turns.end(thumbnails)
        _ = await (nextThumbnail, shownPage)
        XCTAssertEqual(log.all, ["thumbnail let go", "page drawn", "page let go", "thumbnail drawn"])
    }

    func testDrawingsWaitForTheOneBeforeAndAPDFsOwnComeBeforeAnothers() async throws {
        let turns = PDFInkCopyTurns(), log = Log()
        let first = Copy("first", log: log), second = Copy("second", log: log)
        await turns.begin(first, for: .page)
        async let another: Void = Self.draw(second, in: turns)
        try await waitUntil("the other PDF waits") { await turns.waitingCount == 1 }
        async let ownNextPage: Void = Self.draw(first, in: turns)
        try await waitUntil("the PDF's next page waits") { await turns.waitingCount == 2 }
        XCTAssertEqual(log.all, [], "Nothing is drawn, and no copy let go, while a PDF is drawn.")
        await turns.end(first)
        _ = await (another, ownNextPage)
        XCTAssertEqual(log.all, ["first drawn", "first let go", "second drawn"], "The first PDF's file is read once for both its pages.")
        let waitingAtTheEnd = await turns.waitingCount
        XCTAssertEqual(waitingAtTheEnd, 0)
        await Self.draw(first, in: turns)
        XCTAssertEqual(log.all.last, "first drawn", "The turns go on after everything waiting was drawn.")
    }
}
