/**
 * File: PictureGridCaretHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The iPhone's cursor between the photos of a grid: where it is drawn, what typing, Return, Backspace, composed and
 *              pasted text and Undo do there, and what ends it.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */
#if os(iOS)
import XCTest
@testable import GraphiteCore
@testable import GraphiteUI

/// Docs/Inline-images-todo.md section 4, with the shape the phone's own photos have: five of them on one line, none with a size.
/// Each tap goes in where SwiftUI hands it over, at a point measured from the tiles drawn.
@MainActor
final class PictureGridCaretHostedTests: XCTestCase {
    private static let row = "![[One.png]] ![[Two.png]] ![[Three.png]] ![[Four.png]] ![[Five.png]]"
    private static let note = "Text before.\n\n\(row)\n\nText after.\n"
    /// The row split between the second photo and the third, around what is typed there.
    private static func split(around written: String) -> String {
        "Text before.\n\n![[One.png]] ![[Two.png]]\n\n\(written)\n\n![[Three.png]] ![[Four.png]] ![[Five.png]]\n\nText after.\n"
    }

    func testATapInAGapShowsACursorAsHighAsThePhotosAndLeavesTheGridAndTheNote() async throws {
        guard drawsGrids else { return }
        let grid = try await openGrid()
        grid.tapAfter(1)
        XCTAssertTrue(grid.editor.isFirstResponder)
        XCTAssertEqual(grid.session.text, Self.note)
        XCTAssertEqual(grid.editor.selectedRange, NSRange(location: ("Text before.\n\n![[One.png]] ![[Two.png]]" as NSString).length, length: 0),
                       "The note's own selection is at the gap's place in the text.")
        try await letTheEditorSettle(grid)
        XCTAssertTrue(grid.isDrawn, "The photos stay a grid while the cursor is between them.")
        let tile = grid.frameInEditor(of: 1), cursor = try grid.cursorFrame()
        XCTAssertEqual(cursor.height, tile.height, accuracy: 0.5)
        XCTAssertEqual(cursor.minY, tile.minY, accuracy: 0.5)
        XCTAssertEqual(cursor.midX, tile.maxX + PictureGridLayout.spacing / 2, accuracy: 0.5)
    }

    /// With `…png]]` as the text before the cursor, the keyboard's corrections ate all words but the first and the last one typed.
    func testTheKeyboardIsToldThatALineEndsBeforeTheGap() async throws {
        guard drawsGrids else { return }
        let grid = try await openGrid()
        let editor = grid.editor
        func textBeforeCursor() throws -> String? {
            let cursor = try XCTUnwrap(editor.selectedTextRange?.start), wordStart = try XCTUnwrap(editor.position(from: cursor, offset: -5))
            return editor.text(in: try XCTUnwrap(editor.textRange(from: wordStart, to: cursor)))
        }
        grid.tapAfter(1)
        XCTAssertEqual(try textBeforeCursor(), "png]]\n")
        XCTAssertEqual(grid.session.text, Self.note, "Only the keyboard is told so.")
        grid.tapAfter(4)
        XCTAssertEqual(try textBeforeCursor(), "png]]\n", "The end of the row")
        grid.type("Words")
        XCTAssertEqual(try textBeforeCursor(), "Words")
    }

    func testTheGapAndTheBandAtATilesEdgeAreTheTextsAndTheRestIsThePhotos() {
        let shape = PictureGapShape(pictureCount: 5).path(in: CGRect(x: 0, y: 0, width: 360, height: PictureGridLayout.height(count: 5, width: 360)))
        let tiles = PictureGridLayout.frames(count: 5, width: 360)
        func isTheTexts(_ x: CGFloat, _ y: CGFloat) -> Bool { shape.contains(CGPoint(x: x, y: y), eoFill: true) }
        XCTAssertTrue(isTheTexts(tiles[0].maxX + 2, tiles[0].midY), "The middle of the gap")
        XCTAssertTrue(isTheTexts(tiles[0].maxX - 4, tiles[0].midY), "4 points inside a tile")
        XCTAssertFalse(isTheTexts(tiles[0].maxX - 16, tiles[0].midY))
        XCTAssertFalse(isTheTexts(tiles[0].midX, tiles[0].midY))
        XCTAssertTrue(isTheTexts(tiles[2].midX, tiles[4].midY), "The empty place after the last photo")
        XCTAssertTrue(isTheTexts(tiles[0].midX, -4), "Right above the grid, where a tile's button would take the touch too")
    }

    func testTheFirstLetterSplitsTheRowAndOneUndoPutsItBack() async throws {
        guard drawsGrids else { return }
        let grid = try await openGrid()
        grid.tapAfter(1)
        try await letTheEditorSettle(grid)
        for letter in ["H", "e", "y"] {
            grid.type(letter)
            // Each letter is an event of its own, as from the keyboard.
            try await waitUntil("the letter's Undo step") { grid.editor.undoManager?.groupingLevel == 0 }
        }
        XCTAssertEqual(grid.editor.text, Self.split(around: "Hey"))
        XCTAssertEqual(grid.session.text, Self.split(around: "Hey"))
        XCTAssertLessThan(try grid.cursorFrame().height, 60, "An ordinary cursor again")
        // Text put in from here gives every letter an Undo step; the keyboard's own letters are one. The first takes the split along.
        for left in ["He", "H"] {
            grid.editor.undoManager?.undo()
            XCTAssertEqual(grid.session.text, Self.split(around: left))
        }
        grid.editor.undoManager?.undo()
        XCTAssertEqual(grid.session.text, Self.note)
        // Held before the row is styled: it was drawn as its Markdown and photos as wide as the column for a moment.
        XCTAssertEqual(grid.held?.gap, PictureGap(index: 2, cursorPlace: .afterPicture))
        XCTAssertFalse(grid.showsMarkupAtCursor)
        try await waitUntil("the photos a grid again") { grid.isDrawn }
        try await waitUntil("the cursor between the photos again") { grid.held?.gap == PictureGap(index: 2, cursorPlace: .afterPicture) }
        while grid.editor.undoManager?.canRedo == true { grid.editor.undoManager?.redo() }
        XCTAssertEqual(grid.session.text, Self.split(around: "Hey"))
        let textEnd = NSMaxRange((Self.split(around: "Hey") as NSString).range(of: "Hey"))
        try await waitUntil("the cursor behind what was written again") { grid.editor.selectedRange == NSRange(location: textEnd, length: 0) }
    }

    /// The keyboard keeps typing as an Undo step of its own; an Undo that leaves the new line empty goes on to the split.
    func testAnUndoOfTheTypingAloneGoesOnToTheSplit() async throws {
        guard drawsGrids else { return }
        let grid = try await openGrid()
        grid.tapAfter(1)
        grid.type("\n")
        try await waitUntil("the split's Undo step") { grid.editor.undoManager?.groupingLevel == 0 }
        grid.type("H")
        try await waitUntil("the letter's Undo step") { grid.editor.undoManager?.groupingLevel == 0 }
        grid.editor.undoManager?.undo()
        try await waitUntil("the row back") { grid.session.text == Self.note && grid.held != nil }
    }

    func testReturnAndSpaceOnlyMakeTheRoom() async throws {
        guard drawsGrids else { return }
        for key in ["\n", " "] {
            let grid = try await openGrid()
            grid.tapAfter(1)
            grid.type(key)
            XCTAssertEqual(grid.session.text, Self.split(around: ""))
            grid.editor.undoManager?.undo()
            XCTAssertEqual(grid.session.text, Self.note)
            try await waitUntil("the cursor in the gap again") { grid.held != nil }
            grid.type(key)
            XCTAssertEqual(grid.session.text, Self.split(around: ""))
            grid.type("a")
            XCTAssertEqual(grid.session.text, Self.split(around: "a"))
        }
    }

    func testTheEndsOfTheRowAddALineAboveOrBelowIt() async throws {
        guard drawsGrids else { return }
        let last = try await openGrid()
        last.tapAfter(4)
        XCTAssertEqual(last.session.text, Self.note)
        try await letTheEditorSettle(last)
        XCTAssertTrue(last.isDrawn)
        last.type("x")
        XCTAssertEqual(last.session.text, "Text before.\n\n\(Self.row)\n\nx\n\nText after.\n")
        let first = try await openGrid()
        first.tapBefore(0)
        first.type("x")
        XCTAssertEqual(first.session.text, "Text before.\n\nx\n\n\(Self.row)\n\nText after.\n")
    }

    func testBackspaceMarksThePhotoBeforeTheGapAndThenTakesItOut() async throws {
        guard drawsGrids else { return }
        let grid = try await openGrid()
        grid.tapAfter(1)
        try await letTheEditorSettle(grid)
        grid.pressBackspace()
        XCTAssertEqual(grid.session.text, Self.note)
        XCTAssertEqual(grid.held?.isPictureMarked, true)
        grid.pressBackspace()
        XCTAssertEqual(grid.session.text, Self.note.replacingOccurrences(of: " ![[Two.png]]", with: ""))
        XCTAssertEqual(grid.held?.gap, PictureGap(index: 1, cursorPlace: .afterPicture))
        try await waitUntil("four photos in the grid") { grid.isDrawn(pictures: 4) }
        XCTAssertEqual(grid.held?.isPictureMarked, false, "The photo before is not marked by the same key.")
        grid.editor.undoManager?.undo()
        try await waitUntil("the photo back in the grid, and the cursor after it") {
            grid.session.text == Self.note && grid.isDrawn && grid.held?.gap == PictureGap(index: 2, cursorPlace: .afterPicture)
        }
    }

    func testBackspaceLeavesTheLastPhotoAndBeforeTheFirstGoesToTheLineAbove() async throws {
        guard drawsGrids else { return }
        let text = "Text before.\n\n![[One.png]] ![[Two.png]]\n\nText after.\n"
        let grid = try await openGrid(text, pictures: 2)
        grid.tapAfter(1)
        grid.pressBackspace()
        grid.pressBackspace()
        XCTAssertEqual(grid.session.text, "Text before.\n\n![[One.png]]\n\nText after.\n")
        XCTAssertNil(grid.held)
        let other = try await openGrid()
        other.tapBefore(0)
        other.pressBackspace()
        XCTAssertEqual(other.session.text, Self.note)
        XCTAssertEqual(other.editor.selectedRange, NSRange(location: 13, length: 0))
        XCTAssertNil(other.held)
    }

    /// Japanese typed on the phone's keyboard is marked text until a word is chosen. The keyboard hands it over with attributes.
    func testComposedTextIsWrittenOnItsOwnLine() async throws {
        guard drawsGrids else { return }
        for hasAttributes in [false, true] {
            let grid = try await openGrid()
            func compose(_ text: String) {
                let selection = NSRange(location: text.utf16.count, length: 0)
                if hasAttributes {
                    grid.editor.setAttributedMarkedText(NSAttributedString(string: text), selectedRange: selection)
                } else {
                    grid.editor.setMarkedText(text, selectedRange: selection)
                }
            }
            grid.tapAfter(1)
            try await letTheEditorSettle(grid)
            for composed in ["し", "しゃ", "しゃし", "しゃしん"] { compose(composed) }
            XCTAssertEqual(grid.editor.text, Self.split(around: "しゃしん"))
            try await waitUntil("both rows drawn while the word is composed") { grid.isDrawn(pictures: 2) && grid.isDrawn(pictures: 3) }
            compose("写真")
            grid.editor.unmarkText()
            try await waitUntil("the word in the note") { grid.session.text == Self.split(around: "写真") }
        }
    }

    /// Dictation and other system writing can change the text without asking and without the text view's typing methods.
    func testTextThatArrivesInTheGapUnaskedMovesToItsOwnLine() async throws {
        guard drawsGrids else { return }
        let grid = try await openGrid()
        grid.tapAfter(1)
        try await letTheEditorSettle(grid)
        let gap = try XCTUnwrap(grid.editor.selectedTextRange)
        grid.editor.replace(gap, withText: "said aloud")
        try await waitUntil("the words on a line of their own") { grid.session.text == Self.split(around: "said aloud") }
        try await waitUntil("both rows drawn") { grid.isDrawn(pictures: 2) && grid.isDrawn(pictures: 3) }
    }

    func testPastedTextAndAToolbarCommandGetTheRoomToo() async throws {
        guard drawsGrids else { return }
        let pasted = try await openGrid()
        pasted.tapAfter(1)
        UIPasteboard.general.string = "Pasted words"
        addTeardownBlock { @MainActor in UIPasteboard.general.items = [] }
        pasted.editor.paste(nil)
        try await waitUntil("the pasted words") { pasted.session.text == Self.split(around: "Pasted words") }
        let listed = try await openGrid()
        listed.tapAfter(1)
        listed.coordinator.run(.bulletList, in: listed.editor)
        XCTAssertEqual(listed.session.text, Self.split(around: "- "))
    }

    func testTheArrowsStepFromGapToGapAndLeaveTheGridAtItsEnds() async throws {
        guard drawsGrids else { return }
        let grid = try await openGrid()
        grid.tapAfter(1)
        grid.coordinator.run(.key(.moveCursor(.right)), in: grid.editor)
        XCTAssertEqual(grid.held?.gap, PictureGap(index: 3, cursorPlace: .afterPicture))
        grid.coordinator.run(.key(.moveCursor(.left)), in: grid.editor)
        grid.coordinator.run(.key(.moveCursor(.left)), in: grid.editor)
        XCTAssertEqual(grid.held?.gap, PictureGap(index: 1, cursorPlace: .afterPicture))
        try await letTheEditorSettle(grid)
        XCTAssertTrue(grid.isDrawn)
        for _ in 0..<2 { grid.coordinator.run(.key(.moveCursor(.left)), in: grid.editor) }
        XCTAssertNil(grid.held)
        XCTAssertEqual(grid.editor.selectedRange.location, 13, "The empty line above")
    }

    func testACursorPutElsewhereEditSourceAndTheKeyboardGoingEndIt() async throws {
        guard drawsGrids else { return }
        let grid = try await openGrid()
        grid.tapAfter(1)
        grid.editor.selectedRange = NSRange(location: 4, length: 0)
        XCTAssertNil(grid.held)
        XCTAssertLessThan(try grid.cursorFrame().height, 60)
        grid.tapAfter(1)
        XCTAssertNotNil(grid.held)
        grid.context.revealSource?()
        XCTAssertNil(grid.held)
        try await waitUntil("the row's Markdown") { !grid.isDrawn }
        grid.editor.endEditing(true)
        try await waitUntil("the grid again") { grid.isDrawn }
        try grid.findContext()
        grid.tapAfter(1)
        XCTAssertNotNil(grid.held)
        grid.editor.endEditing(true)
        XCTAssertNil(grid.held)
        try await letTheEditorSettle(grid)
        XCTAssertTrue(grid.isDrawn)
        XCTAssertEqual(grid.session.text, Self.note)
    }

    func testAHeldPhotosMenuStartsWithWritingBesideIt() async throws {
        guard drawsGrids else { return }
        let grid = try await openGrid()
        let point = CGPoint(x: grid.frames[1].midX, y: grid.frames[1].midY)
        let menu = try XCTUnwrap(RenderedBlockEditSourceMenu.installed(on: grid.view)).makeMenu(at: point)
        let writing = try XCTUnwrap(menu.children.first as? UIMenu)
        XCTAssertEqual(writing.children.map(\.title), ["Write Before", "Write After"])
        XCTAssertTrue(writing.options.contains(.displayInline))
        grid.context.writingItems(at: point).last?.action?()
        XCTAssertEqual(grid.session.text, Self.split(around: ""))
        XCTAssertTrue(grid.editor.isFirstResponder)
        grid.type("Caption")
        XCTAssertEqual(grid.session.text, Self.split(around: "Caption"))
    }

    // MARK: Helpers

    /// Only the iPhone draws a line of photos as a grid; elsewhere there is nothing here to test.
    private var drawsGrids: Bool { SettingsDevice.current == .phone }

    /// A line of photos drawn as a grid in the hosted workspace.
    @MainActor
    private final class Grid {
        let hosted: HostedNoteEditor
        let coordinator: NativeMarkdownEditor.Coordinator
        let pictureCount: Int
        private(set) var view = UIView()
        private(set) var context = RenderedBlockMenuContext()

        var editor: MarkdownTextView { hosted.editor }
        var session: MarkdownSession { hosted.session }
        var held: PictureGridCaret.Held? { coordinator.pictureGridCaret.held }
        var showsMarkupAtCursor: Bool { coordinator.styling.revealsMarkupAtSelection }
        var frames: [CGRect] { context.drawnPictures?.frames.map(\.frame) ?? [] }
        var isDrawn: Bool { isDrawn(pictures: pictureCount) }

        init(hosted: HostedNoteEditor, pictureCount: Int) throws {
            self.hosted = hosted
            self.pictureCount = pictureCount
            coordinator = try XCTUnwrap(hosted.coordinator)
        }

        private func gridView(pictures count: Int) -> UIView? {
            editor.layoutIfNeeded()
            return editor.subviews.first { view in
                let frames = RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.frames ?? []
                return !view.isHidden && frames.count == count && frames.allSatisfy { picture in picture.frame.width > 20 }
            }
        }

        func isDrawn(pictures count: Int) -> Bool { gridView(pictures: count) != nil }

        func findContext() throws {
            view = try XCTUnwrap(gridView(pictures: pictureCount))
            context = try XCTUnwrap(RenderedBlockEditSourceMenu.installed(on: view)?.context)
        }

        func tapAfter(_ index: Int) { context.placeCaretBesidePicture?(CGPoint(x: frames[index].maxX + 1, y: frames[index].midY)) }
        func tapBefore(_ index: Int) { context.placeCaretBesidePicture?(CGPoint(x: frames[index].minX - 1, y: frames[index].midY)) }
        func frameInEditor(of index: Int) -> CGRect { editor.convert(frames[index], from: view) }
        func cursorFrame() throws -> CGRect { editor.caretRect(for: try XCTUnwrap(editor.selectedTextRange?.start)) }

        /// As the keyboard does: it asks, then writes.
        func type(_ text: String) {
            guard coordinator.textView(editor, shouldChangeTextIn: editor.selectedRange, replacementText: text) else { return }
            editor.insertText(text)
        }

        func pressBackspace() {
            let range = NSRange(location: editor.selectedRange.location - 1, length: 1)
            guard coordinator.textView(editor, shouldChangeTextIn: range, replacementText: "") else { return }
            editor.deleteBackward()
        }
    }

    private func openGrid(_ text: String = PictureGridCaretHostedTests.note, pictures count: Int = 5) async throws -> Grid {
        let colors: [(String, UIColor)] = [("One.png", .systemRed), ("Two.png", .systemBlue), ("Three.png", .systemGreen), ("Four.png", .systemOrange),
                                           ("Five.png", .systemPurple)]
        var pictures: [String: Data] = [:]
        for (name, color) in colors {
            pictures[name] = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 400)).image { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 300, height: 400))
            }.pngData()
        }
        let grid = try Grid(hosted: try await HostedNoteEditor.open(text, pictures: pictures, for: self), pictureCount: count)
        try await waitUntil("the photos drawn as a grid") { grid.isDrawn }
        try grid.findContext()
        return grid
    }

    /// The styling that follows the keyboard and a change of selection waits for the next turns of the main thread.
    private func letTheEditorSettle(_ grid: Grid) async throws {
        for _ in 0..<5 {
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
            grid.editor.layoutIfNeeded()
        }
    }
}
#endif
