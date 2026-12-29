/**
 * File: ReadingHeadingJumpHostedTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: A jump to a heading far down or up a note read begins close to the heading, and ends with it at the top.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// The scroll to a heading animated over the whole note and built every row on the way: the longest frame of a jump in a
/// long note was 350 ms on the iPhone (Docs/Snappiness-iPhone-and-iPad-todo.md, section 11).
@MainActor
final class ReadingHeadingJumpHostedTests: XCTestCase {
    @Observable
    final class Jumps {
        var request: HeadingScrollRequest?
    }

    private struct JumpingPreview: View {
        @Bindable var jumps: Jumps
        @State private var handledToken: UUID?
        let note: ShownNote
        /// The character a note opened again starts at, as its tab keeps it.
        var startingLocation: Int?

        var body: some View {
            MarkdownPreview(source: note.source, path: note.path, root: note.root, index: note.index, configuration: ReadingConfiguration(),
                            headingScrollRequest: $jumps.request, handledScrollToken: $handledToken, navigate: { _, _ in },
                            openPDF: { _, _ in }, updateProperties: nil, blocksCache: note.cache, savedPosition: note.position,
                            takeStart: { startingLocation.map(NoteViewStart.location) })
        }
    }

    /// A note in a window of its own, with the place its reading view was left at.
    @MainActor
    private final class ShownNote {
        let source: String
        let path: VaultPath
        let root: URL
        let index: VaultIndex
        let cache = ReadingBlocksCache()
        let position = ReadingPosition()
        let jumps = Jumps()
        let window: UIWindow

        init(source: String, root: URL) throws {
            self.source = source
            self.root = root
            path = try VaultPath("Lecture.md")
            index = try VaultIndex(databaseURL: root.appendingPathComponent("index.sqlite"))
            window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first))
            window.rootViewController = UIHostingController(rootView: AnyView(JumpingPreview(jumps: jumps, note: self)))
            window.makeKeyAndVisible()
        }

        func show(_ view: AnyView) { (window.rootViewController as? UIHostingController<AnyView>)?.rootView = view }
        func close() { window.isHidden = true; window.rootViewController = nil }
        func location(ofSection section: Int) -> Int { (source as NSString).range(of: "## Section \(section)\n").location }
        func jump(toSection section: Int) { jumps.request = HeadingScrollRequest(anchor: NotePreviewDocument.anchor(forHeading: "Section \(section)")) }

        /// How far below the visible top the section's heading row begins.
        func distanceToTop(ofSection section: Int) throws -> CGFloat {
            let block = try XCTUnwrap(position.block(containing: location(ofSection: section)))
            return try XCTUnwrap(position.frame(ofBlock: block.identifier), "Section \(section) is laid out.").minY - position.visibleTop
        }
    }

    private var shownNote: ShownNote?

    override func tearDown() async throws {
        shownNote?.close()
        shownNote = nil
    }

    func testAJumpFarDownOrUpANoteBeginsCloseToTheHeadingAndEndsAtIt() async throws {
        let root = try TemporaryVault.make(prefix: "HeadingJump", for: self).root
        let note = try await shown((0..<120).map { section in
            "## Section \(section)\n\nNotes for section \(section). This paragraph gives the reading view enough text to scroll over.\n\n"
        }.joined(), root: root)
        for section in [100, 10] { try await assertAFarJump(toSection: section, in: note) }
    }

    /// The rows between hold pictures, diagrams, formulas and tables that were never drawn, so the stack only guesses at
    /// their heights. The heading ends where a jump from near by puts it.
    func testAFarJumpInANoteOfPicturesDiagramsAndFormulasEndsAtTheHeading() async throws {
        let root = try TemporaryVault.make(prefix: "HeadingJump", for: self).root
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 420)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 420))
        }
        try XCTUnwrap(picture.pngData()).write(to: root.appendingPathComponent("Figure.png"))
        let kinds = ["![[Figure.png]]", "```mermaid\nflowchart TD\n    A[Fetch] --> B[Decode]\n    B --> C[Execute]\n```",
                     "$$\\sum_{i=1}^{n} \\frac{x_i}{1 + x_i^2}$$", "| Name | Size |\n| --- | --- |\n| L1 | 32 KB |\n| L2 | 1 MB |"]
        let note = try await shown((0..<80).map { section in
            "## Section \(section)\n\nNotes for section \(section).\n\n\(kinds[section % kinds.count])\n\n"
        }.joined(), root: root)
        for section in [64, 9] {
            try await assertAFarJump(toSection: section, in: note)
            let distanceAfterFarJump = try note.distanceToTop(ofSection: section)
            for nearSection in [section + 1, section] {
                note.jump(toSection: nearSection)
                try await waitForRest(atSection: nearSection, in: note)
            }
            XCTAssertEqual(distanceAfterFarJump, try note.distanceToTop(ofSection: section), accuracy: 1,
                           "Section \(section) is where a jump from near by puts it.")
        }
    }

    func testASecondJumpWhileTheFirstStillScrollsWinsAndTheNoteComesBackWhereItWasLeft() async throws {
        let root = try TemporaryVault.make(prefix: "HeadingJump", for: self).root
        let note = try await shown((0..<120).map { section in
            "## Section \(section)\n\nNotes for section \(section). This paragraph gives the reading view enough text to scroll over.\n\n"
        }.joined(), root: root)
        let scroller = try XCTUnwrap(Self.scroller(in: note.window))
        for (first, second) in [(100, 30), (80, 85), (5, 70)] {
            let start = scroller.contentOffset.y
            note.jump(toSection: first)
            try await waitUntil("the jump to section \(first) moves the note") { abs(scroller.contentOffset.y - start) > 1 }
            note.jump(toSection: second)
            try await waitForRest(atSection: second, in: note)
        }
        // Another file and back: the reading view is made anew, at the place it was left at.
        let distance = try note.distanceToTop(ofSection: 70), leftAt = note.position.topLocation()
        note.show(AnyView(Text("Another note")))
        try await waitUntil("the note is gone") { Self.scroller(in: note.window) == nil }
        note.show(AnyView(JumpingPreview(jumps: Jumps(), note: note, startingLocation: leftAt)))
        try await waitForRest(atSection: 70, in: note)
        XCTAssertEqual(try note.distanceToTop(ofSection: 70), distance, accuracy: 3, "The note comes back where it was left.")
    }

    private func shown(_ source: String, root: URL) async throws -> ShownNote {
        let note = try ShownNote(source: source, root: root)
        shownNote = note
        try await waitUntil("the note is laid out") { note.position.hasLaidOutBlocks && Self.scroller(in: note.window) != nil }
        return note
    }

    /// Jumps to a section far off and follows which section is at the top in each frame: those close to it, on the side the
    /// view was on, and none on the way there. That the note scrolls there is told by its offset: on iPhone Duo's closed
    /// display one section, or none, fits between where the scroll begins and the heading.
    private func assertAFarJump(toSection section: Int, in note: ShownNote) async throws {
        let source = note.source as NSString
        func sectionAtTop() -> Int {
            let line = source.lineRange(for: NSRange(location: note.position.topLocation() ?? 0, length: 0))
            return source.substring(to: line.upperBound).components(separatedBy: "## Section ").count - 2
        }
        let start = sectionAtTop()
        let scroller = try XCTUnwrap(Self.scroller(in: note.window))
        var seen = [start], offsetsNearby: Set<CGFloat> = []
        _ = await SteadyFrameWork.run(frames: 60) { frameNumber in
            if frameNumber == 0 { note.jump(toSection: section) }
            if seen.last != sectionAtTop() { seen.append(sectionAtTop()) }
            if seen.count > 1 { offsetsNearby.insert(scroller.contentOffset.y) }
        }
        try await waitForRest(atSection: section, in: note)
        let shown = seen.dropFirst(), distance = abs(section - start)
        XCTAssertGreaterThan(distance, 40, "The jump is a long one.")
        XCTAssertTrue(shown.allSatisfy { shownSection in abs(shownSection - section) < distance / 3 },
                      "Nothing on the way to section \(section) is shown: \(seen).")
        // With Reduce Motion the note is at the heading at once, and nothing scrolls.
        if !GraphiteMotion.isReduced {
            XCTAssertGreaterThan(offsetsNearby.count, 4, "The scroll to section \(section) is seen: \(offsetsNearby.sorted()).")
            // Before iOS 27 the stack's estimate of the rows it has not made puts one frame three or four sections past the
            // heading (iOS 26.5); the next one is on the right side.
            let firstFrames: Int
            if #available(iOS 27, *) { firstFrames = 1 } else { firstFrames = 2 }
            XCTAssertTrue(shown.prefix(firstFrames).contains { shownSection in section > start ? shownSection < section : shownSection > section },
                          "It comes from the side the view was on: \(seen).")
        }
    }

    /// Waits until the section's heading is at the top and the note has not moved for half a second.
    private func waitForRest(atSection section: Int, in note: ShownNote) async throws {
        let location = note.location(ofSection: section)
        var restingOffset: CGFloat?, restingSince = Date.now
        try await waitUntil("section \(section) rests at the top") {
            let offset = Self.scroller(in: note.window)?.contentOffset.y
            guard let offset, offset == restingOffset, note.position.topLocation() == location else {
                restingOffset = offset
                restingSince = .now
                return false
            }
            return Date.now.timeIntervalSince(restingSince) > 0.5
        }
    }

    private static func scroller(in view: UIView) -> UIScrollView? {
        if let scroller = view as? UIScrollView, scroller.contentSize.height > scroller.bounds.height * 3 { return scroller }
        return view.subviews.lazy.compactMap { subview in Self.scroller(in: subview) }.first
    }
}
#endif
