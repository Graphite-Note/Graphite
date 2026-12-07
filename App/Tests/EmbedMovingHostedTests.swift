/**
 * File: EmbedMovingHostedTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Moving embeds by touch in Live Preview on the iPhone and the iPad, in the hosted workspace's own text
 *              view: each embed's view carries an enabled drag beside its menu, a lifted picture moves between
 *              blocks, into a list and beside another picture as one Undo, and a swipe over a picture still scrolls.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 06/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
@testable import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// Docs/Embed-moving-todo.md. A drag session cannot be made in a test, so the drag's steps are driven through the
/// mover's own entry points (`beginMove`, `updateTarget`, `dropMove`), which the drag and drop delegates call; the
/// pictures are made-up files in the vault, found by the index.
@MainActor
final class EmbedMovingHostedTests: XCTestCase {
    private var window: UIWindow?
    private static let fillerLines = (1...40).map { number in "Filler line \(number) of made-up text." }.joined(separator: "\n\n")
    private let note = """
    # Moving

    Intro text.

    ![[Red.png|200]]

    Middle text.

    ![[Blue.png|160]] ![[Green.png|160]]

    - one
    - two

    Last text.

    \(fillerLines)

    """

    override func tearDown() async throws {
        window?.endEditing(true)
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testEveryEmbedsViewCarriesAnEnabledDragBesideItsMenu() async throws {
        let (editor, _, _) = try await openNote(note)
        let coordinator = try XCTUnwrap(editor.delegate as? NativeMarkdownEditor.Coordinator)
        for marker in ["![[Red.png", "![[Blue.png"] {
            let view = try blockView(at: marker, in: editor)
            let drag = try XCTUnwrap(view.interactions.compactMap { interaction in interaction as? UIDragInteraction }.first, marker)
            XCTAssertTrue(drag.isEnabled, "On the iPhone too, where a drag is off by default.")
            XCTAssertTrue(drag.delegate === coordinator.embedMoving)
            XCTAssertNotNil(RenderedBlockEditSourceMenu.installed(on: view), "The menu stays, shown while the finger rests.")
            XCTAssertNotNil(RenderedBlockEditSourceMenu.installed(on: view)?.context.moveEmbed, "VoiceOver's Move Up and Move Down.")
        }
        XCTAssertTrue(editor.interactions.contains { interaction in interaction === coordinator.embedMoving.dropInteraction })
    }

    func testALiftedPictureMovesBetweenBlocksAsOneEditAndOneUndo() async throws {
        let (editor, session, window) = try await openNote(note)
        let moving = try mover(of: editor)
        let view = try blockView(at: "![[Red.png", in: editor)
        XCTAssertTrue(moving.beginMove(at: CGPoint(x: 40, y: view.bounds.midY), in: view))
        XCTAssertEqual(moving.move?.isSinglePicture, true)
        moving.updateTarget(atWindowPoint: try linePoint(at: "Last text", in: editor, window: window))
        guard case .place(let place)? = moving.move?.target else { return XCTFail("The finger at a paragraph's top is a place between blocks.") }
        XCTAssertEqual(place.container, .ownLine)
        XCTAssertTrue(moving.dropMove())
        moving.endMove()
        XCTAssertTrue(session.text.contains("- two\n\n![[Red.png|200]]\n\nLast text."), "The picture stands before the last paragraph, its size kept.")
        XCTAssertFalse(session.text.contains("Intro text.\n\n![[Red.png"))
        editor.undoManager?.undo()
        try await waitUntil("one undo puts it back") { session.text == self.note }
    }

    func testAPictureLetGoBetweenListItemsBecomesAnItem() async throws {
        let (editor, session, window) = try await openNote(note)
        let moving = try mover(of: editor)
        let view = try blockView(at: "![[Red.png", in: editor)
        XCTAssertTrue(moving.beginMove(at: CGPoint(x: 40, y: view.bounds.midY), in: view))
        moving.updateTarget(atWindowPoint: try linePoint(at: "- two", in: editor, window: window))
        XCTAssertEqual(moving.move?.target, .place(EmbedDropPlace(location: (note as NSString).range(of: "- two").location, container: .listItem(prefix: "- "))))
        XCTAssertTrue(moving.dropMove())
        moving.endMove()
        XCTAssertTrue(session.text.contains("- one\n- ![[Red.png|200]]\n- two\n"))
    }

    func testAPictureJoinsAnotherPicturesRowOnTheHalfItIsLetGoAndLeavesItAgain() async throws {
        let (editor, session, window) = try await openNote(note)
        let moving = try mover(of: editor)
        let redView = try blockView(at: "![[Red.png", in: editor)
        let rowView = try blockView(at: "![[Blue.png", in: editor)
        let rowFrames = try await pictureFrames(in: rowView, count: 2)
        XCTAssertTrue(moving.beginMove(at: CGPoint(x: 40, y: redView.bounds.midY), in: redView))
        let greenRightHalf = rowView.convert(CGPoint(x: rowFrames[1].maxX - 10, y: rowFrames[1].midY), to: window)
        moving.updateTarget(atWindowPoint: greenRightHalf)
        XCTAssertEqual(moving.move?.target, .beside(embed: (note as NSString).range(of: "![[Green.png|160]]"), side: .right))
        let bar = try XCTUnwrap(moving.move?.markFrame)
        XCTAssertGreaterThan(bar.height, bar.width, "The drop line turns into a vertical bar beside the picture.")
        attachScreenshot(named: "The bar beside the row's last picture")
        XCTAssertTrue(moving.dropMove())
        moving.endMove()
        XCTAssertTrue(session.text.contains("Middle text.\n\n![[Blue.png|160]] ![[Green.png|160]] ![[Red.png|200]]\n"))

        // Out of the row again: the row's first picture, lifted alone, onto a line of its own after the list.
        var joinedRow: UIView?
        try await waitUntil("the row's view, made again for its three pictures") {
            joinedRow = try? self.placedBlockView(at: "![[Blue.png", in: editor)
            return joinedRow.map { view in RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.frames.count == 3 } ?? false
        }
        let joinedFrames = try await pictureFrames(in: try XCTUnwrap(joinedRow), count: 3)
        XCTAssertTrue(moving.beginMove(at: CGPoint(x: joinedFrames[0].midX, y: joinedFrames[0].midY), in: try XCTUnwrap(joinedRow)))
        guard case .pictureInRow? = moving.move?.moved else { return XCTFail("A finger on one picture of a row lifts that picture alone.") }
        moving.updateTarget(atWindowPoint: try linePoint(at: "Last text", in: editor, window: window))
        XCTAssertTrue(moving.dropMove())
        moving.endMove()
        XCTAssertTrue(session.text.contains("Middle text.\n\n![[Green.png|160]] ![[Red.png|200]]\n\n- one\n- two\n\n![[Blue.png|160]]\n\nLast text."))
        editor.undoManager?.undo()
        try await waitUntil("undo takes the picture back into its row") { session.text.contains("![[Blue.png|160]] ![[Green.png|160]] ![[Red.png|200]]") }
        editor.undoManager?.undo()
        try await waitUntil("a second undo takes it out of the row") { session.text == self.note }
    }

    /// After a move has changed the note, a picture let go on another's half still joins it. With real touches, after a
    /// first move past a base, TextKit measured the hidden lines at the picture view's top as the base's, and the second
    /// picture went between blocks instead; the view's block is now found by its key. This short note does not show
    /// that measurement, so the test guards the sequence, not the cause.
    func testAPictureJoinsAnotherAfterAnEarlierMove() async throws {
        let text = "# Pictures\n\nIntro text.\n\n![[Red.png|200]]\n\nMiddle text.\n\n![[Blue.png|160]]\n\nBetween text.\n\n![[Green.png|160]]\n\nLast text.\n\n\(Self.fillerLines)\n"
        let (editor, session, window) = try await openNote(text)
        let moving = try mover(of: editor)
        let redView = try blockView(at: "![[Red.png", in: editor)
        XCTAssertTrue(moving.beginMove(at: CGPoint(x: 40, y: redView.bounds.midY), in: redView))
        moving.updateTarget(atWindowPoint: try linePoint(at: "Last text", in: editor, window: window))
        XCTAssertTrue(moving.dropMove())
        moving.endMove()
        let moved = session.text as NSString
        XCTAssertGreaterThan(moved.range(of: "![[Red.png").location, moved.range(of: "![[Blue.png").location, "The picture went down past the next one.")

        var blueView: UIView?
        var greenView: UIView?
        try await waitUntil("the pictures' views placed again after the move") {
            blueView = try? self.placedBlockView(at: "![[Blue.png", in: editor)
            greenView = try? self.placedBlockView(at: "![[Green.png", in: editor)
            return [blueView, greenView].allSatisfy { view in
                view.map { view in RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.frames.count == 1 } ?? false
            }
        }
        let blue = try XCTUnwrap(blueView)
        let green = try XCTUnwrap(greenView)
        let blueFrames = try await pictureFrames(in: blue, count: 1)
        XCTAssertTrue(moving.beginMove(at: CGPoint(x: 40, y: green.bounds.midY), in: green))
        let blueRightHalf = blue.convert(CGPoint(x: blueFrames[0].maxX - 10, y: blueFrames[0].midY), to: window)
        moving.updateTarget(atWindowPoint: blueRightHalf)
        let point = editor.convert(blueRightHalf, from: window)
        let handles = try XCTUnwrap(editor.delegate as? NativeMarkdownEditor.Coordinator).blockHandles
        let underFinger = editor.subviews.filter { view in
            view.frame.contains(point) && view.interactions.contains { interaction in interaction is UIDragInteraction }
        }.map { view in "\(view.frame) hidden \(view.isHidden) top offset \(String(describing: handles.characterOffset(atHeightOf: CGPoint(x: 1, y: view.frame.minY + 1), in: editor)))" }
        XCTAssertEqual(moving.move?.target, .beside(embed: (session.text as NSString).range(of: "![[Blue.png|160]]"), side: .right),
                       "Views under the finger: \(underFinger); Blue's line at \((session.text as NSString).range(of: "![[Blue.png").location)")
        XCTAssertTrue(moving.dropMove())
        moving.endMove()
        XCTAssertTrue(session.text.contains("![[Blue.png|160]] ![[Green.png|160]]\n"))
    }

    func testVoiceOversMoveDownPassesTheNextBlock() async throws {
        let (editor, session, _) = try await openNote(note)
        let view = try blockView(at: "![[Red.png", in: editor)
        RenderedBlockEditSourceMenu.installed(on: view)?.context.moveEmbed?(true)
        XCTAssertTrue(session.text.contains("Intro text.\n\nMiddle text.\n\n![[Red.png|200]]\n\n![[Blue.png"))
    }

    func testASwipeOverAPictureStillScrollsTheNote() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let (editor, _, window) = try await openNote(note)
        let view = try blockView(at: "![[Red.png", in: editor)
        let start = view.convert(CGPoint(x: 60, y: view.bounds.midY), to: window)
        let offsetBefore = editor.contentOffset.y
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: [start])
        await touches.slide(to: [CGPoint(x: start.x, y: start.y - 220)], steps: 10)
        touches.end()
        let scrolled = editor.contentOffset.y - offsetBefore
        XCTAssertGreaterThan(scrolled, 150, "The finger's swipe over the picture scrolls the note with it.")
        XCTAssertNil(try mover(of: editor).move, "A swipe lifts nothing.")
    }

    /// Lines of made-up text of different lengths, so that no two stretches of the note look alike in a picture of
    /// the screen.
    private static func varyingLines(_ name: String) -> String {
        (1...40).map { number in "\(name) line \(number) " + String(repeating: "word ", count: number % 7) }.joined(separator: "\n\n")
    }

    /// Carried down past a screen of text by the note's autoscroll and let go high, in the middle or low on the
    /// screen, the picture lands at the drop line, the text above the line stays still, and nothing moves afterwards.
    /// UIKit kept the screen's first line by its character offset, which the picture's text taken out above moved into
    /// another line, and the note jumped by a line or more (60 to 190 points on the iPad).
    func testAPictureCarriedDownPastAScreenLandsAtTheDropLineAndTheTextAboveStaysStill() async throws {
        let text = "# Far\n\nIntro text.\n\n![[Red.png|200]]\n\n\(Self.varyingLines("Early"))\n\nAbove text.\n\nTarget text.\n\n\(Self.varyingLines("Late"))\n"
        for fraction in [0.3, 0.55, 0.75] as [CGFloat] {
            let drop = try await measureDrop(in: text, liftedFrom: nil, fraction: fraction)
            XCTAssertGreaterThan(drop.offsetBefore, 1000, "Carried past a screen. \(drop)")
            XCTAssertEqual(drop.pictureTop, drop.dropLine, accuracy: 8, "Let go at \(fraction), the picture is at the drop line. \(drop)")
            if drop.rowsAbove > 60 { XCTAssertEqual(drop.textAboveShift, 0, "The text above the drop line does not move. \(drop)") }
            XCTAssertEqual(drop.textBelowShift, drop.textBelowShiftLater, "Nothing moves afterwards. \(drop)")
            XCTAssertEqual(drop.offsetLater, drop.offsetAfter, "\(drop)")
            XCTAssertEqual(drop.pictureTopLater, drop.pictureTop, "\(drop)")
        }
    }

    /// Carried up past a screen of text and let go in the middle or low on the screen, the picture lands at the drop
    /// line and the note does not scroll. Let go low, the cursor, which goes to the line after the picture, was below
    /// the screen, and the note scrolled to it.
    func testAPictureCarriedUpLandsAtTheDropLineAndTheNoteDoesNotScroll() async throws {
        let text = "# Far\n\n\(Self.varyingLines("Early"))\n\nAbove text.\n\nTarget text.\n\n\(Self.varyingLines("Middle"))\n\n"
            + "![[Red.png|200]]\n\nAfter picture.\n\n\(Self.varyingLines("Late"))\n"
        for fraction in [0.5, 0.75] as [CGFloat] {
            let drop = try await measureDrop(in: text, liftedFrom: "![[Red.png", fraction: fraction)
            XCTAssertEqual(drop.offsetAfter, drop.offsetBefore, accuracy: 0.5, "The note keeps its scroll offset. \(drop)")
            XCTAssertEqual(drop.offsetLater, drop.offsetBefore, accuracy: 0.5, "\(drop)")
            // On the iPhone the window drawn before the drop still shows the lines from before the carry (the
            // autoscroll driven from the test reaches lines TextKit has only estimated), so the screen is compared
            // on the iPad only; the iPhone's carry up was checked with real touches.
            guard UIDevice.current.userInterfaceIdiom == .pad else { continue }
            XCTAssertEqual(drop.textAboveShift, 0, "The text above the drop line does not move. \(drop)")
            XCTAssertEqual(drop.pictureTop, drop.dropLine, accuracy: 8, "Let go at \(fraction), the picture is at the drop line. \(drop)")
        }
    }

    /// Moved down within the screen, the picture's old place closes, and the text above that place and the text after
    /// the drop line stay still.
    func testAPictureMovedDownOnTheScreenKeepsTheTextAfterTheDropLineStill() async throws {
        let text = "# Near\n\n\(Self.varyingLines("Early"))\n\nIntro text.\n\n![[Red.png|200]]\n\nMiddle text.\n\nTarget text.\n\n\(Self.varyingLines("Late"))\n"
        let drop = try await measureDrop(in: text, liftedFrom: "![[Red.png", carriedToTarget: false)
        XCTAssertGreaterThan(drop.rowsBeforeLifted, 60, "\(drop)")
        XCTAssertEqual(drop.textBeforeLiftedShift, 0, "The text above the picture's old place does not move. \(drop)")
        XCTAssertEqual(drop.textBelowShift, 0, "The text after the drop line does not move. \(drop)")
        XCTAssertEqual(drop.textBelowShiftLater, 0, "\(drop)")
    }

    /// What a drop moves on the screen, in points of the window: how far the text above the drop line and the text
    /// below it moved, half a second and two seconds after the drop, and where the picture's view landed.
    private struct DropMeasure: CustomStringConvertible {
        var offsetBefore: CGFloat = 0
        var offsetAfter: CGFloat = 0
        var offsetLater: CGFloat = 0
        /// The drop line's top in the window.
        var dropLine: CGFloat = 0
        var textAboveShift = 0
        var textAboveShiftLater = 0
        var textBelowShift = 0
        var textBelowShiftLater = 0
        /// The moved picture's view in the window, half a second and two seconds after the drop.
        var pictureTop: CGFloat = 0
        var pictureTopLater: CGFloat = 0
        /// How many rows of the screen the text above the drop line had, too few to compare when it was let go high.
        var rowsAbove = 0
        /// How far the text above the lifted picture's old place moved, when that place was on the screen.
        var textBeforeLiftedShift = 0
        var rowsBeforeLifted = 0

        var description: String {
            "offset \(offsetBefore) → \(offsetAfter) → \(offsetLater); text above the drop line moved \(textAboveShift) then \(textAboveShiftLater), "
                + "below \(textBelowShift) then \(textBelowShiftLater), above the old place \(textBeforeLiftedShift); drop line \(dropLine), picture \(pictureTop) then \(pictureTopLater)"
        }
    }

    /// Lifts Red.png, scrolled to it first when `liftedFrom` is given, carries it to "Target text" as the autoscroll
    /// would unless `carriedToTarget` is false (the target is on the screen already), lets it go there, and measures
    /// in pictures of the window how far the text on either side of the drop line moved.
    private func measureDrop(in text: String, liftedFrom: String?, carriedToTarget: Bool = true, fraction: CGFloat = 0.4) async throws -> DropMeasure {
        let (editor, session, window) = try await openNote(text, embedViewsShown: liftedFrom == nil ? 1 : 0)
        let moving = try mover(of: editor)
        if let liftedFrom { try await scroll(editor, toShow: liftedFrom) }
        let view = try await waitForBlockView(at: "![[Red.png", in: editor)
        let liftedTop = view.convert(CGPoint.zero, to: window).y
        XCTAssertTrue(moving.beginMove(at: CGPoint(x: 40, y: view.bounds.midY), in: view))
        if carriedToTarget { try await carry(moving, in: editor, window: window, toShow: "Target text", atFraction: fraction) }
        try await waitUntilSettled("the note stops scrolling", polls: 15) { [editor.contentOffset.y] }
        moving.updateTarget(atWindowPoint: try linePoint(at: "Target text", in: editor, window: window))
        var measure = DropMeasure()
        let mark = try XCTUnwrap(moving.move?.markFrame)
        measure.offsetBefore = editor.contentOffset.y
        measure.dropLine = editor.convert(mark, to: window).minY
        let visible = editor.convert(editor.bounds.inset(by: editor.adjustedContentInset), to: window)
        let above = Int(visible.minY + 8)...max(Int(visible.minY + 8), Int(measure.dropLine - 6))
        let below = Int(measure.dropLine + 8)...max(Int(measure.dropLine + 8), Int(visible.maxY - 8))
        measure.rowsAbove = above.count
        let beforeLifted = Int(visible.minY + 8)...max(Int(visible.minY + 8), Int(liftedTop - 6))
        measure.rowsBeforeLifted = carriedToTarget ? 0 : beforeLifted.count
        try XCTUnwrap(editor.delegate as? NativeMarkdownEditor.Coordinator).blockHandles.hideInsertionMark()
        let before = WindowRows(window: window, columns: editor.convert(editor.bounds, to: window))
        attachScreenshot(named: "Before the drop")
        XCTAssertTrue(moving.dropMove())
        moving.endMove()
        func placed() -> [CGFloat] {
            [editor.contentOffset.y, (try? placedBlockView(at: "![[Red.png", in: editor))??.convert(CGPoint.zero, to: window).y ?? -1]
        }
        try await waitUntilSettled("the drop is laid out", polls: 25, placed)
        XCTAssertTrue(session.text.contains("![[Red.png|200]]\n\nTarget text."),
                      "The picture went before the target: \(session.text.components(separatedBy: "![[Red.png|200]]").first?.suffix(60) ?? "")")
        measure.offsetAfter = editor.contentOffset.y
        let after = WindowRows(window: window, columns: editor.convert(editor.bounds, to: window))
        measure.textAboveShift = before.shift(to: after, rows: above)
        measure.textBelowShift = before.shift(to: after, rows: below)
        if !carriedToTarget { measure.textBeforeLiftedShift = before.shift(to: after, rows: beforeLifted) }
        measure.pictureTop = (try? placedBlockView(at: "![[Red.png", in: editor))??.convert(CGPoint.zero, to: window).y ?? -1
        attachScreenshot(named: "After the drop")
        // Still for a second and a half, past the second the drop holds the scroll offset.
        try await waitUntilSettled("the note stays still", polls: 75, placed)
        let later = WindowRows(window: window, columns: editor.convert(editor.bounds, to: window))
        measure.textAboveShiftLater = before.shift(to: later, rows: above)
        measure.textBelowShiftLater = before.shift(to: later, rows: below)
        measure.offsetLater = editor.contentOffset.y
        measure.pictureTopLater = (try? placedBlockView(at: "![[Red.png", in: editor))??.convert(CGPoint.zero, to: window).y ?? -1
        window.isHidden = true
        return measure
    }

    /// Holds the lifted picture near the editor's bottom edge, or its top edge, until the note's own autoscroll has
    /// brought the line holding `text` to `fraction` of the editor's height, as a finger carries an embed past a
    /// screen of text.
    private func carry(_ moving: TouchEmbedMoving, in editor: MarkdownTextView, window: UIWindow, toShow text: String,
                       atFraction fraction: CGFloat) async throws {
        // Where the line is, found from what is laid out at the wanted height of the screen: TextKit only estimates
        // where text far from the screen is.
        let handles = try XCTUnwrap(editor.delegate as? NativeMarkdownEditor.Coordinator).blockHandles
        let location = (editor.text as NSString).range(of: text).location
        func characterAtWantedHeight() -> Int {
            handles.characterOffset(atHeightOf: CGPoint(x: 1, y: editor.contentOffset.y + editor.bounds.height * fraction), in: editor) ?? 0
        }
        let isDown = characterAtWantedHeight() < location
        for _ in 0..<600 {
            let character = characterAtWantedHeight()
            if isDown ? character >= location : character <= location { break }
            let visible = editor.bounds.inset(by: editor.adjustedContentInset)
            let edge = CGPoint(x: visible.midX, y: isDown ? visible.maxY - 20 : visible.minY + 20)
            let offset = editor.contentOffset.y
            moving.updateTarget(atWindowPoint: editor.convert(edge, to: window))
            try await waitUntil("the autoscroll steps", timeoutSeconds: 2) { editor.contentOffset.y != offset }
        }
        // The finger leaves the edge, which stops the autoscroll.
        let visible = editor.bounds.inset(by: editor.adjustedContentInset)
        moving.updateTarget(atWindowPoint: editor.convert(CGPoint(x: visible.midX, y: visible.midY), to: window))
    }

    private func waitForBlockView(at marker: String, in editor: MarkdownTextView) async throws -> UIView {
        var found: UIView?
        try await waitUntil("the view over \(marker)") {
            found = try? self.placedBlockView(at: marker, in: editor)
            return found != nil
        }
        return try XCTUnwrap(found)
    }

    /// The top of the line holding `text`, laid out as the drop line is measured.
    private func lineTop(of text: String, in editor: MarkdownTextView) throws -> CGFloat {
        let source = editor.text as NSString
        let location = source.range(of: text).location
        let handles = try XCTUnwrap(editor.delegate as? NativeMarkdownEditor.Coordinator).blockHandles
        return try XCTUnwrap(handles.destinationHeight(location, source: source, in: editor))
    }

    /// Scrolls the line holding `text` to two fifths of the way down the editor, as the autoscroll carries a lifted
    /// embed, and lets the rendered blocks there be placed.
    private func scroll(_ editor: MarkdownTextView, toShow text: String) async throws {
        let top = try lineTop(of: text, in: editor)
        editor.contentOffset.y = max(-editor.adjustedContentInset.top, top - editor.bounds.height * 0.4)
        editor.layoutIfNeeded()
        try await waitUntilSettled("the note is laid out there", polls: 15) { [editor.contentOffset.y, editor.contentSize.height] }
    }

    /// Waits until `measure` has given the same answer for `polls` polls in a row, 20 ms apart.
    private func waitUntilSettled(_ description: String, polls: Int, _ measure: () -> [CGFloat]) async throws {
        var lastAnswer: [CGFloat] = []
        var unchangedPolls = 0
        try await waitUntil(description) {
            let answer = measure()
            unchangedPolls = answer == lastAnswer ? unchangedPolls + 1 : 0
            lastAnswer = answer
            return unchangedPolls >= polls
        }
    }

    // MARK: Helpers

    private func mover(of editor: MarkdownTextView) throws -> TouchEmbedMoving {
        try XCTUnwrap(editor.delegate as? NativeMarkdownEditor.Coordinator).embedMoving
    }

    /// The rendered block's view over the line holding `marker`: the view whose top is that line's, found as the mover
    /// finds a view's block (the caret of a concealed line is not where its view is drawn).
    private func blockView(at marker: String, in editor: MarkdownTextView) throws -> UIView {
        try XCTUnwrap(try placedBlockView(at: marker, in: editor), "The view over \(marker)")
    }

    /// The view `blockView(at:in:)` finds, or nil while it is not placed yet, without failing the test.
    private func placedBlockView(at marker: String, in editor: MarkdownTextView) throws -> UIView? {
        let source = editor.text as NSString
        let location = source.range(of: marker).location
        XCTAssertNotEqual(location, NSNotFound, marker)
        let lineStart = source.lineRange(for: NSRange(location: location, length: 0)).location
        let handles = try XCTUnwrap(editor.delegate as? NativeMarkdownEditor.Coordinator).blockHandles
        return editor.subviews.first { view in
            view.interactions.contains { interaction in interaction is UIDragInteraction } && view.frame.minX >= 0
                && handles.characterOffset(atHeightOf: CGPoint(x: 1, y: view.frame.minY + 1), in: editor) == lineStart
        }
    }

    /// Where the view draws its pictures, once they have loaded.
    private func pictureFrames(in view: UIView, count: Int) async throws -> [CGRect] {
        var frames: [CGRect] = []
        try await waitUntil("the pictures drawn") {
            frames = RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.frames.map(\.frame) ?? []
            return frames.count == count && frames.allSatisfy { frame in frame.width > 20 }
        }
        return frames
    }

    /// A point of the window just below the top of the line holding `text`.
    private func linePoint(at text: String, in editor: MarkdownTextView, window: UIWindow) throws -> CGPoint {
        let location = (editor.text as NSString).range(of: text).location
        let start = try XCTUnwrap(editor.position(from: editor.beginningOfDocument, offset: location))
        let caret = editor.caretRect(for: start)
        return editor.convert(CGPoint(x: caret.minX + 20, y: caret.minY + 2), to: window)
    }

    private func openNote(_ text: String, embedViewsShown: Int = 2) async throws -> (MarkdownTextView, MarkdownSession, UIWindow) {
        let vault = try TemporaryVault.make(prefix: "EmbedMoving", files: ["Moving.md": text], for: self)
        let directory = vault.root
        for (name, color) in [("Red.png", UIColor.systemRed), ("Blue.png", .systemBlue), ("Green.png", .systemGreen)] {
            try Self.pictureData(color: color).write(to: directory.appendingPathComponent(name))
        }
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        workspace.index = index
        _ = try await index.reconcile(root: directory)
        let path = try VaultPath("Moving.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        let controller = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        var found: MarkdownTextView?
        try await waitUntil("the note's editor with its embeds' views") {
            found = Self.descendants(of: controller.view).first { editor in editor.window != nil && editor.text == session.text && editor.bounds.width > 0 }
            return found.map { editor in editor.subviews.filter { view in view.interactions.contains { $0 is UIDragInteraction } }.count >= embedViewsShown } ?? false
        }
        let editor = try XCTUnwrap(found)
        editor.layoutIfNeeded()
        return (editor, session, window)
    }

    private static func descendants(of parent: UIView) -> [MarkdownTextView] {
        parent.subviews.flatMap { child in ((child as? MarkdownTextView).map { [$0] } ?? []) + descendants(of: child) }
    }

    /// A 4:3 picture of one colour.
    private static func pictureData(color: UIColor) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300), format: format).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        }
        return try XCTUnwrap(image.pngData())
    }

    private func attachScreenshot(named name: String) {
        guard let window else { return }
        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// A picture of a window, each row of points cut into darkness sums of a few columns: enough to find how far a stretch
/// of text moved between two pictures.
@MainActor
private struct WindowRows {
    private static let columnCount = 24
    let rows: [[Int]]

    init(window: UIWindow, columns: CGRect) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let width = Int(window.bounds.width), height = Int(window.bounds.height)
        var pixels = [UInt8](repeating: 255, count: width * height)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(image.cgImage!, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let left = max(Int(columns.minX), 0), right = min(Int(columns.maxX), width)
        let columnWidth = max((right - left) / Self.columnCount, 1)
        rows = (0..<height).map { row in
            (0..<Self.columnCount).map { column in
                var sum = 0
                for x in (left + column * columnWidth)..<min(left + (column + 1) * columnWidth, right) { sum += 255 - Int(pixels[row * width + x]) }
                return sum
            }
        }
    }

    /// How many points down the rows `band` of this picture moved in `other`: the shift, from 200 up to 200 down,
    /// that matches them best.
    func shift(to other: WindowRows, rows band: ClosedRange<Int>) -> Int {
        var best = (shift: 0, score: Int.max)
        for shift in -200...200 {
            var score = 0, count = 0
            for row in band where row + shift >= 0 && row + shift < other.rows.count && row >= 0 && row < rows.count {
                score += zip(rows[row], other.rows[row + shift]).reduce(0) { total, pair in total + abs(pair.0 - pair.1) }
                count += 1
            }
            guard count > band.count / 2 else { continue }
            let mean = score / count
            if mean < best.score { best = (shift, mean) }
        }
        return best.shift
    }
}
#endif
