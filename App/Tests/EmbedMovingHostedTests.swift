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

    private func openNote(_ text: String) async throws -> (MarkdownTextView, MarkdownSession, UIWindow) {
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
            return found.map { editor in editor.subviews.filter { view in view.interactions.contains { $0 is UIDragInteraction } }.count >= 2 } ?? false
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
#endif
