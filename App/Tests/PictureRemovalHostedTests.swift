/**
 * File: PictureRemovalHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: On the iPhone and the iPad, the menu of a pressed picture ends with Remove from Note and Delete Picture…,
 *              and each acts on the picture pressed, in a row as in a line of its own, without moving the note, and in a table.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */
#if os(iOS)
import XCTest
@testable import GraphiteCore
@testable import GraphiteUI

/// Docs/Inline-images-todo.md section 3, in the hosted workspace's own text view with made-up pictures.
@MainActor
final class PictureRemovalHostedTests: XCTestCase {
    private static let filler = (1...30).map { number in "Filler line \(number) of made-up text." }.joined(separator: "\n\n")
    private static let note = "\(filler)\n\n![[Red.png]] ![[Blue.png]] ![[Green.png]]\n\nBetween.\n\n![[Blue.png|150]]\n\n\(filler)\n"

    func testRemovingThePressedPictureOfARowKeepsTheOthersAndTheScrollPlace() async throws {
        let (note, menu) = try await openNote(onLineOf: "![[Red.png]]", pictures: 3)
        let context = menu.context
        let offset = note.editor.contentOffset
        let frames = try XCTUnwrap(context.drawnPictures?.frames)
        let point = CGPoint(x: frames[1].frame.midX, y: frames[1].frame.midY)
        let items = try XCTUnwrap(context.removalItemsAtPoint?(point))
        XCTAssertEqual(items.map(\.title), ["Remove from Note", "Delete Picture…"])
        XCTAssertEqual(items.map(\.isDestructive), [false, true])
        XCTAssertEqual(context.removalItemsAtPoint?(CGPoint(x: -50, y: -50)).count, 0, "Beside the pictures nothing is offered.")
        let interaction = UIContextMenuInteraction(delegate: menu)
        XCTAssertEqual(menu.contextMenuInteraction(interaction, configurationForMenuAtLocation: point)?.preferredMenuElementOrder, .priority,
                       "The two stay the farthest from the finger when the menu opens above the picture.")

        items[0].action?()
        let expected = Self.note.replacingOccurrences(of: " ![[Blue.png]]", with: "")
        try await waitUntil("the picture gone from the editor") { note.editor.text == expected }
        XCTAssertEqual(note.session.text, expected)
        XCTAssertEqual(note.editor.contentOffset.y, offset.y, accuracy: 1, "The cursor is at the note's start; the note stays where it was.")

        await note.workspace.undoLastFileAction()
        try await waitUntil("the picture back in the editor") { note.editor.text == Self.note }
        XCTAssertEqual(note.editor.contentOffset.y, offset.y, accuracy: 1)
    }

    func testTheNotesOwnUndoBringsARemovedPictureBack() async throws {
        let (note, menu) = try await openNote(onLineOf: "![[Blue.png|150]]", pictures: 1)
        let context = menu.context
        let frame = try XCTUnwrap(context.drawnPictures?.frames.first?.frame)
        try XCTUnwrap(context.removalItemsAtPoint?(CGPoint(x: frame.midX, y: frame.midY)).first).action?()
        try await waitUntil("the picture and its line gone") {
            note.editor.text == Self.note.replacingOccurrences(of: "![[Blue.png|150]]\n\n", with: "")
        }
        note.editor.undoManager?.undo()
        try await waitUntil("one undo puts it back") { note.session.text == Self.note }
    }

    func testDeletingFromTheMenuOnlyAsks() async throws {
        let (note, menu) = try await openNote(onLineOf: "![[Blue.png|150]]", pictures: 1)
        let context = menu.context
        let frame = try XCTUnwrap(context.drawnPictures?.frames.first?.frame)
        try XCTUnwrap(context.removalItemsAtPoint?(CGPoint(x: frame.midX, y: frame.midY)).last).action?()
        try await waitUntil("the question") { note.workspace.deletionQuestions.picture != nil }
        XCTAssertEqual(note.workspace.deletionQuestions.picture?.otherNoteCount, 0)
        XCTAssertEqual(note.session.text, Self.note)
        note.workspace.deletionQuestions.picture = nil
    }

    /// The command replaces the table while the menu closes, and the system then asks where the lifted picture goes back
    /// to: a table that had left the window stopped the app, for these two commands as for Edit Source before them.
    func testACommandOnAPictureInATableThatReplacesTheTableLeavesNothingToShrinkBackTo() async throws {
        let table = "| Plant | Picture |\n| --- | --- |\n| Tulip | ![[Red.png\\|80]] |\n| Hedge | ![[Green.png\\|80]] |\n"
        let note = try await HostedNoteEditor.open(table, pictures: Self.pictures(), for: self)
        var tableView: UIView?
        try await waitUntil("the table's two pictures") {
            note.editor.layoutIfNeeded()
            tableView = note.editor.subviews.first { view in
                RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.frames.count == 2
            }
            return tableView != nil
        }
        let view = try XCTUnwrap(tableView)
        let menu = try XCTUnwrap(RenderedBlockEditSourceMenu.installed(on: view))
        let interaction = try XCTUnwrap(view.interactions.compactMap { interaction in interaction as? UIContextMenuInteraction }.first)
        let frame = try XCTUnwrap(menu.context.drawnPictures?.frames.last?.frame)
        let point = CGPoint(x: frame.midX, y: frame.midY)
        let configuration = try XCTUnwrap(menu.contextMenuInteraction(interaction, configurationForMenuAtLocation: point))
        XCTAssertNotNil(menu.contextMenuInteraction(interaction, previewForHighlightingMenuWithConfiguration: configuration))

        try XCTUnwrap(menu.context.removalItemsAtPoint?(point).first).action?()
        let preview = menu.contextMenuInteraction(interaction, previewForDismissingMenuWithConfiguration: configuration)
        XCTAssertEqual(preview == nil, view.window == nil, "A picture goes back to its table only while the table is shown.")
        try await waitUntil("the picture gone from its cell") {
            note.editor.text == table.replacingOccurrences(of: " ![[Green.png\\|80]]", with: "")
        }
    }

    // MARK: Helpers

    private static func pictures() -> [String: Data] {
        var pictures: [String: Data] = [:]
        for (name, color) in [("Red.png", UIColor.systemRed), ("Blue.png", .systemBlue), ("Green.png", .systemGreen)] {
            let size = CGSize(width: 400, height: 300)
            pictures[name] = UIGraphicsImageRenderer(size: size).image { context in
                color.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }.pngData()
        }
        return pictures
    }

    /// Opens the note scrolled to the line starting with `line`, and gives that line's menu once its pictures are drawn.
    private func openNote(onLineOf line: String, pictures count: Int) async throws -> (HostedNoteEditor, RenderedBlockEditSourceMenu) {
        let note = try await HostedNoteEditor.open(Self.note, pictures: Self.pictures(), for: self)
        let editor = note.editor
        let coordinator = try XCTUnwrap(note.coordinator)
        let lineStart = (Self.note as NSString).range(of: line).location
        var menu: RenderedBlockEditSourceMenu?
        try await waitUntil("the pictures of \(line)") {
            editor.layoutIfNeeded()
            let view = editor.subviews.first { view in
                view.interactions.compactMap { interaction in (interaction as? EmbedDragInteraction)?.blockKey }.first
                    .flatMap(coordinator.embedMoving.blockLocation) == lineStart
            }
            menu = view.flatMap(RenderedBlockEditSourceMenu.installed(on:))
            // Followed until it rests: the lines above take their height only as they are drawn, which moves the place.
            let lowestOffset = max(0, editor.contentSize.height - editor.bounds.height)
            let wantedOffset = view.map { view in max(0, view.frame.minY - 200) } ?? editor.contentOffset.y + 40
            let isInPlace = view != nil && abs(editor.contentOffset.y - wantedOffset) < 1
            if !isInPlace { editor.contentOffset.y = min(wantedOffset, lowestOffset) }
            return isInPlace && menu?.context.drawnPictures?.frames.count == count
        }
        return (note, try XCTUnwrap(menu))
    }
}
#endif
