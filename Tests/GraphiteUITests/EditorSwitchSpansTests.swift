/**
 * File: EditorSwitchSpansTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Reading what the note editor shows, before a switch of view or a new theme, does not make TextKit create
 *              the paragraphs below the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class EditorSwitchSpansTests: XCTestCase {
    /// Counts the paragraphs TextKit creates.
    private final class ParagraphCounter: NSObject, NSTextLayoutManagerDelegate {
        private(set) var createdCount = 0

        func textLayoutManager(_ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation,
                               in textElement: NSTextElement) -> NSTextLayoutFragment {
            createdCount += 1
            return NSTextLayoutFragment(textElement: textElement, range: textElement.elementRange)
        }
    }

    private static let paragraphCount = 2_000

    private func makeFixture() async throws -> MacMarkdownEditorFixture {
        try await MacMarkdownEditorFixture(text: (0..<Self.paragraphCount).map { number in "Paragraph \(number)." }.joined(separator: "\n"))
    }

    /// What `switchSnapshot` returns, and how many paragraphs it had TextKit create.
    private func snapshotCountingParagraphs(of fixture: MacMarkdownEditorFixture,
                                            _ granularity: EditorSwitchSpans.Granularity) throws -> (snapshot: NoteViewSwitchSnapshot, createdCount: Int) {
        let textLayoutManager = try XCTUnwrap(fixture.textView.textLayoutManager)
        let counter = ParagraphCounter()
        textLayoutManager.delegate = counter
        defer { textLayoutManager.delegate = fixture.coordinator }
        return (try XCTUnwrap(fixture.coordinator.switchSnapshot(of: fixture.textView, granularity)), counter.createdCount)
    }

    /// The snapshot walked on to the note's end, and each key typed later moved all those paragraphs.
    func testReadingWhatIsShownCreatesNoParagraphsBelowTheScreen() async throws {
        let fixture = try await makeFixture()
        defer { fixture.tearDown() }
        let line = (fixture.textView.string as NSString).range(of: "Paragraph 500.")
        fixture.scrollToTop(ofCharacter: line.location)
        fixture.textView.layoutSubtreeIfNeeded()
        for granularity in [EditorSwitchSpans.Granularity.lines, .paragraphs] {
            let (snapshot, createdCount) = try snapshotCountingParagraphs(of: fixture, granularity)
            XCTAssertLessThan(createdCount, 100, "Only paragraphs around the screen, of \(Self.paragraphCount).")
            XCTAssertFalse(snapshot.isAtTop)
            XCTAssertTrue(snapshot.spans.contains { span in span.location == line.location }, "The line at the top is among them.")
        }
    }

    /// The second switch took over the deadline of the first, passed by then: the first block to take another height ended the
    /// hold, and the note was left 351 points from the text read.
    func testASwitchToTheTextOfAnEarlierSwitchHoldsItForItsOwnSecond() async throws {
        let fixture = try await makeFixture()
        defer { fixture.tearDown() }
        let clock = ManualClock()
        fixture.coordinator.switchClock = clock
        fixture.scrollToTop(ofCharacter: (fixture.textView.string as NSString).range(of: "Paragraph 500.").location)
        fixture.textView.layoutSubtreeIfNeeded()
        let snapshot = try XCTUnwrap(fixture.coordinator.switchSnapshot(of: fixture.textView, .paragraphs))
        for switchNumber in 1...2 {
            fixture.coordinator.pendingJump = .keepingShownText(snapshot, .paragraphs)
            fixture.coordinator.performPendingJumpIfReady(in: fixture.textView)
            let hold = try XCTUnwrap(fixture.coordinator.shownTextHold)
            XCTAssertEqual(hold.deadline, clock.now + EditorShownTextHold.duration, "Switch \(switchNumber)")
            // Placed again for a block's new height, the text is not held for longer.
            clock.advance(by: .milliseconds(300))
            fixture.coordinator.keepHeldShownText(in: fixture.textView)
            XCTAssertEqual(fixture.coordinator.shownTextHold?.deadline, hold.deadline, "Switch \(switchNumber)")
            clock.advance(by: .seconds(5))
        }
    }

    /// Just restyled, the paragraph on screen wait for their layout, and the walk must still end below them.
    func testReadingWhatIsShownAfterARestyleEndsBelowTheScreen() async throws {
        let fixture = try await makeFixture()
        defer { fixture.tearDown() }
        fixture.coordinator.restyleEverything(in: fixture.textView)
        XCTAssertLessThan(try snapshotCountingParagraphs(of: fixture, .lines).createdCount, 200, "Only paragraphs around the screen, of \(Self.paragraphCount).")
    }
}
#endif
