/**
 * File: CursorAtPicturesMacTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: On the Mac, a cursor that comes to a line of photos stands above, below or between them, whatever brought it there,
 *              and the photos and the page stay as they are.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Docs/Inline-images-todo.md section 6. The clicks are the window's own mouse events on the text view, which put the cursor in the
/// photos' hidden line: all of them turned into their Markdown, and the note jumped. Clicks in the photos' own view are called, as
/// SwiftUI's taps do not answer events sent to a test's window.
@MainActor
final class CursorAtPicturesMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
    }

    override func tearDown() async throws {
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows = []
        try await super.tearDown()
    }

    private static let row = "![[One.png|150]] ![[Two.png|150]] ![[Three.png|150]]"
    private static let secondRow = "![[Two.png|150]] ![[One.png|150]]"
    private static let note = "Text before.\n\n\(row)\n\nText after.\n"
    private static func split(around text: String) -> String {
        "Text before.\n\n![[One.png|150]]\n\n\(text)\n\n![[Two.png|150]] ![[Three.png|150]]\n\nText after.\n"
    }

    // MARK: Clicks

    func testAClickInTheEmptyPageUnderTheLastPhotosWritesBelowThem() async throws {
        let note = try await openNote("Text before.\n\n\(Self.row)", rows: [3])
        let photos = note.photos(ofRow: 0), scrollPlace = note.textView.visibleRect.origin
        try note.click(at: CGPoint(x: photos[0].midX, y: photos[2].maxY + 60))
        XCTAssertEqual(note.held?.gap, PictureGap(index: 3, cursorPlace: .below))
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0), photos, "The photos stay as they are, where they are.")
        XCTAssertEqual(note.textView.visibleRect.origin, scrollPlace)
        let standing = try note.cursorFrame()
        XCTAssertGreaterThan(standing.minY, photos[2].maxY)
        XCTAssertLessThan(standing.height, 40)
        note.type("x")
        XCTAssertEqual(note.session.text, "Text before.\n\n\(Self.row)\n\nx")
        try await waitUntil("the photos still drawn") { note.photos(ofRow: 0) == photos }
        let written = try note.systemCursorFrame()
        XCTAssertEqual(written.midY, standing.midY, accuracy: 2, "The letter is written where the cursor stood.")
    }

    func testAClickInTheMarginStandsBesideTheNearestPhoto() async throws {
        let note = try await openNote("\(Self.row)\nText right under.\n", rows: [3])
        let photos = note.photos(ofRow: 0), scrollPlace = note.textView.visibleRect.origin
        for (point, gap) in [(CGPoint(x: photos[2].maxX + 90, y: photos[2].midY), PictureGap(index: 3, cursorPlace: .afterPicture)),
                             (CGPoint(x: 6, y: photos[0].midY), PictureGap(index: 0, cursorPlace: .beforePicture)),
                             (CGPoint(x: 6, y: photos[0].maxY - 4), PictureGap(index: 0, cursorPlace: .beforePicture))] {
            try note.click(at: point)
            XCTAssertEqual(note.held?.gap, gap, "A click at \(point)")
            try await note.settle()
            XCTAssertEqual(note.photos(ofRow: 0), photos)
            XCTAssertEqual(note.textView.visibleRect.origin, scrollPlace)
        }
    }

    func testAClickRightAboveTheFirstPhotosOfANoteWritesAboveThem() async throws {
        let note = try await openNote("\(Self.row)\nText right under.\n", rows: [3])
        let photos = note.photos(ofRow: 0)
        try note.click(at: CGPoint(x: photos[1].midX, y: photos[1].minY - 13))
        XCTAssertEqual(note.held?.gap, PictureGap(index: 0, cursorPlace: .above))
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0), photos)
        let cursor = try note.cursorFrame()
        XCTAssertLessThan(cursor.maxY, photos[0].minY)
        XCTAssertGreaterThan(cursor.width, cursor.height, "It lies above the photos.")
        note.type("x")
        XCTAssertEqual(note.session.text, "x\n\n\(Self.row)\nText right under.\n")
    }

    /// AppKit says nothing of a click that leaves the selection as it is, and all the margin is the end of the hidden line.
    func testAClickInTheMarginMovesTheCursorThatStandsBelowThePhotosAlready() async throws {
        let note = try await openNote("\(Self.row)\nText right under.\n", rows: [3])
        let photos = note.photos(ofRow: 0)
        note.coordinator.standBetweenPictures(in: PictureGap(index: 3, cursorPlace: .below), at: (Self.row as NSString).length, of: note.textView)
        try await note.settle()
        try note.click(at: CGPoint(x: photos[2].maxX + 90, y: photos[2].midY))
        XCTAssertEqual(note.held?.gap, PictureGap(index: 3, cursorPlace: .afterPicture))
        try await note.settle()
        XCTAssertEqual(try note.cursorFrame().midY, photos[2].midY, accuracy: 1)
        XCTAssertEqual(note.photos(ofRow: 0), photos)
    }

    func testAClickBetweenTwoPhotosShowsACursorAsHighAsThem() async throws {
        let note = try await openNote(Self.note, rows: [3])
        let photos = note.photos(ofRow: 0)
        try await note.clickInBlock(at: CGPoint(x: (photos[0].maxX + photos[1].minX) / 2, y: photos[0].midY))
        XCTAssertEqual(note.held?.gap.index, 1)
        XCTAssertEqual(note.textView.selectedRange(), NSRange(location: ("Text before.\n\n![[One.png|150]]" as NSString).length, length: 0))
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0), photos)
        let cursor = try note.cursorFrame(), drawnCursor = note.coordinator.pictureGridCaret.drawnCursor
        XCTAssertEqual(cursor.height, photos[0].height, accuracy: 1)
        XCTAssertGreaterThan(cursor.minX, photos[0].maxX - 1)
        XCTAssertLessThan(cursor.maxX, photos[1].minX + 1)
        XCTAssertEqual(drawnCursor.frame, cursor)
        XCTAssertTrue(drawnCursor.superview === note.textView && !drawnCursor.isHidden)
        XCTAssertEqual(note.textView.insertionPointColor, .clear, "Only the cursor beside the photos is seen.")
        note.textView.setSelectedRange(NSRange(location: 2, length: 0))
        XCTAssertNil(drawnCursor.superview)
        XCTAssertNotEqual(note.textView.insertionPointColor, .clear, "The text has the system's cursor again.")
    }

    /// The cursor the note was left with is in the photos' line: the click that gives the note the keyboard is somewhere else.
    func testANoteTakingTheKeyboardKeepsThePhotosItsCursorWasLeftAt() async throws {
        let note = try await openNote(Self.note, rows: [3])
        note.edit(at: 16)
        XCTAssertNotNil(note.held)
        note.window.makeFirstResponder(nil)
        XCTAssertNil(note.held)
        try await note.settle()
        let photos = note.photos(ofRow: 0)
        XCTAssertEqual(photos.count, 3)
        note.window.makeFirstResponder(note.textView)
        XCTAssertNotNil(note.held)
        XCTAssertEqual(note.photos(ofRow: 0), photos)
        try note.click(at: CGPoint(x: 40, y: photos[0].maxY + 60))
        XCTAssertNil(note.held)
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0), photos)
    }

    /// The cursor above and the one below a photo higher than the window scroll nothing for a click.
    func testAClickBelowAPhotoHigherThanTheWindowMovesNothing() async throws {
        let lines = (1...60).map { number in "Line \(number)" }.joined(separator: "\n")
        let note = try await openNote("Text right above.\n![[One.png|600]]\n\(lines)\n", rows: [1], height: 300)
        let photo = note.photos(ofRow: 0)[0]
        note.textView.scroll(CGPoint(x: 0, y: photo.maxY - 100))
        try await note.settle()
        let scrollPlace = note.textView.visibleRect.origin, photos = note.photos(ofRow: 0)
        try note.click(at: CGPoint(x: photos[0].maxX + 10, y: photos[0].maxY - 20))
        XCTAssertEqual(note.held?.gap, PictureGap(index: 1, cursorPlace: .below))
        try await note.settle()
        XCTAssertEqual(note.textView.visibleRect.origin, scrollPlace)
        // AppKit scrolls to the cursor's place in the text after a key, which is hidden at the top of the photo.
        note.textView.scrollRangeToVisible(note.textView.selectedRange())
        XCTAssertEqual(note.textView.visibleRect.origin, scrollPlace)
    }

    // MARK: Keys

    func testArrowKeysGoFromTheTextThroughEveryGapAndOut() async throws {
        let text = "Text\n\(Self.row)\nEnd\n"
        let note = try await openNote(text, rows: [3])
        note.edit(at: 4)
        let photos = note.photos(ofRow: 0)
        var gaps: [Int?] = []
        for _ in 0..<4 {
            note.textView.moveRight(nil)
            gaps.append(note.held?.gap.index)
        }
        XCTAssertEqual(gaps, [0, 1, 2, 3])
        note.textView.moveRight(nil)
        XCTAssertNil(note.held)
        let end = (text as NSString).range(of: "End").location
        XCTAssertEqual(note.textView.selectedRange(), NSRange(location: end, length: 0))
        note.textView.moveLeft(nil)
        XCTAssertEqual(note.held?.gap.index, 3)
        // A jump over a word stays in the hidden line, and is one step at least.
        for index in [2, 1, 0] {
            note.textView.moveWordLeft(nil)
            XCTAssertEqual(note.held?.gap.index, index)
        }
        note.textView.moveUp(nil)
        XCTAssertNil(note.held)
        XCTAssertLessThan(note.textView.selectedRange().location, 5)
        note.textView.moveDown(nil)
        XCTAssertNotNil(note.held)
        note.textView.moveDown(nil)
        XCTAssertNil(note.held)
        XCTAssertGreaterThanOrEqual(note.textView.selectedRange().location, end)
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0), photos)
        XCTAssertEqual(note.session.text, text)
    }

    /// The hidden line can go on after its last photo: the arrow key took the cursor onto the space and back, for ever.
    func testAnArrowKeyGoesOnFromPhotosWithASpaceAfterThem() async throws {
        let text = "Text\n\(Self.secondRow)  \nEnd\n"
        let note = try await openNote(text, rows: [2])
        note.edit(at: ("Text\n\(Self.secondRow)" as NSString).length)
        XCTAssertEqual(note.held?.gap.index, 2)
        note.textView.moveRight(nil)
        XCTAssertNil(note.held)
        XCTAssertEqual(note.textView.selectedRange(), NSRange(location: (text as NSString).range(of: "End").location, length: 0))
    }

    func testTheFirstLetterSplitsTheRowAndOneUndoPutsItBack() async throws {
        let note = try await openNote(Self.note, rows: [3])
        let photos = note.photos(ofRow: 0)
        try await note.clickInBlock(at: CGPoint(x: photos[0].maxX + 1, y: photos[0].midY))
        for letter in ["H", "e", "y"] {
            note.type(letter)
            try await note.settle()
        }
        XCTAssertEqual(note.session.text, Self.split(around: "Hey"))
        XCTAssertNil(note.held)
        note.coordinator.noteUndoManager.undo()
        XCTAssertEqual(note.session.text, Self.note)
        XCTAssertEqual(note.held?.gap, PictureGap(index: 1, cursorPlace: .afterPicture))
        try await waitUntil("the photos where they were") { note.layOut(); return note.photos(ofRow: 0) == photos }
        while note.coordinator.noteUndoManager.canRedo { note.coordinator.noteUndoManager.redo() }
        XCTAssertEqual(note.session.text, Self.split(around: "Hey"))
        XCTAssertEqual(note.textView.selectedRange(), NSRange(location: NSMaxRange((note.session.text as NSString).range(of: "Hey")), length: 0))
    }

    func testReturnAndSpaceOnlyMakeTheRoom() async throws {
        let keys: [(MarkdownMacTextView) -> Void] = [{ view in view.insertNewline(nil) }, { view in view.insertLineBreak(nil) },
                                                     { view in view.insertText(" ", replacementRange: view.selectedRange()) }]
        for pressKey in keys {
            let note = try await openNote(Self.note, rows: [3])
            note.edit(at: 30)
            XCTAssertEqual(note.held?.gap.index, 1)
            pressKey(note.textView)
            XCTAssertEqual(note.session.text, Self.split(around: ""))
            note.type("a")
            XCTAssertEqual(note.session.text, Self.split(around: "a"))
        }
    }

    func testBackspaceAndForwardDeleteMarkAPhotoAndThenTakeItOut() async throws {
        let withoutTwo = Self.note.replacingOccurrences(of: " ![[Two.png|150]]", with: "")
        let keys: [(name: String, gap: Int, press: (MarkdownMacTextView) -> Void)] = [
            ("Backspace", 2, { view in view.deleteBackward(nil) }), ("a word's Backspace", 2, { view in view.deleteWordBackward(nil) }),
            ("forward delete", 1, { view in view.deleteForward(nil) })
        ]
        for key in keys {
            let note = try await openNote(Self.note, rows: [3])
            let photos = note.photos(ofRow: 0), location = try XCTUnwrap(PictureGap.locations(onLineAt: 14, in: Self.note as NSString))[key.gap]
            note.edit(at: location)
            key.press(note.textView)
            XCTAssertEqual(note.session.text, Self.note, key.name)
            XCTAssertEqual(note.held?.isPictureMarked, true, key.name)
            XCTAssertEqual(note.coordinator.pictureGridCaret.mark.frame, photos[1], key.name)
            key.press(note.textView)
            XCTAssertEqual(note.session.text, withoutTwo, key.name)
            XCTAssertEqual(note.held?.gap, PictureGap(index: 1, cursorPlace: .afterPicture), key.name)
            XCTAssertNil(note.coordinator.pictureGridCaret.mark.superview)
            try await waitUntil("two photos in the row") { note.layOut(); return note.photos(ofRow: 0).count == 2 }
            note.coordinator.noteUndoManager.undo()
            XCTAssertEqual(note.session.text, Self.note, key.name)
            XCTAssertEqual(note.held?.gap, PictureGap(index: 2, cursorPlace: .afterPicture), key.name)
        }
    }

    /// Japanese is marked text until a word is chosen.
    func testComposedTextIsWrittenOnItsOwnLine() async throws {
        let note = try await openNote(Self.note, rows: [3])
        note.edit(at: 30)
        note.textView.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        note.textView.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        note.textView.insertText("日本", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(note.session.text, Self.split(around: "日本"))
    }

    func testPastedTextAndCommandsGetTheRoomToo() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("pasted", forType: .string)
        let pasted = try await openNote(Self.note, rows: [3])
        pasted.textView.pastingPasteboard = pasteboard
        // As in the app, which asks the plugins first: AppKit's own paste reads the Mac's clipboard, not the test's.
        pasted.textView.offerPasteToPlugins = { _, _ in false }
        pasted.edit(at: 30)
        pasted.textView.paste(nil)
        try await waitUntil("the text pasted") { pasted.session.text == Self.split(around: "pasted") }
        let pastedPlain = try await openNote(Self.note, rows: [3])
        pastedPlain.edit(at: 30)
        pastedPlain.textView.makeRoomBetweenPictures()
        XCTAssertTrue(pastedPlain.textView.readSelection(from: pasteboard, type: .string))
        XCTAssertEqual(pastedPlain.session.text, Self.split(around: "pasted"))
        let commanded = try await openNote(Self.note, rows: [3])
        commanded.edit(at: 30)
        XCTAssertTrue(commanded.session.runsOnEachSelection(.heading(2)), "From the menu bar")
        XCTAssertEqual(commanded.session.text, Self.split(around: "## "))
    }

    func testDeletingTheEmptyLineBesidePhotosLeavesThemAsTheyAre() async throws {
        let note = try await openNote(Self.note, rows: [3]), rowStart = 14
        note.edit(at: rowStart + (Self.row as NSString).length + 1)
        let photos = note.photos(ofRow: 0)
        note.textView.deleteBackward(nil)
        XCTAssertEqual(note.session.text, "Text before.\n\n\(Self.row)\nText after.\n")
        XCTAssertEqual(note.held?.gap.index, 3)
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0), photos)
        note.edit(at: rowStart - 1)
        note.textView.deleteForward(nil)
        XCTAssertEqual(note.session.text, "Text before.\n\(Self.row)\nText after.\n")
        XCTAssertEqual(note.held?.gap.index, 0)
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0).map(\.size), photos.map(\.size))
    }

    // MARK: The Markdown

    func testEditSourceShowsTheMarkdownUntilTheCursorLeavesTheLine() async throws {
        let note = try await openNote(Self.note, rows: [3])
        try note.context(ofRow: 0).revealSource?()
        try await waitUntil("the photos' Markdown") { note.layOut(); return note.photos(ofRow: 0).isEmpty }
        XCTAssertNil(note.held)
        note.textView.setSelectedRange(NSRange(location: 20, length: 0))
        XCTAssertNil(note.held, "Moving in the Markdown stays in it.")
        note.type("x")
        XCTAssertNil(note.held, "And so does typing.")
        note.textView.deleteBackward(nil)
        note.textView.setSelectedRange(NSRange(location: 2, length: 0))
        try await waitUntil("the photos drawn again") { note.layOut(); return note.photos(ofRow: 0).count == 3 }
        note.textView.setSelectedRange(NSRange(location: 20, length: 0))
        XCTAssertNotNil(note.held)
    }

    func testTheFindBarShowsTheMarkdownOfAPhotosNameUntilTheNoteIsWrittenIn() async throws {
        let note = try await openNote(Self.note, rows: [3])
        let name = (Self.note as NSString).range(of: "Two.png")
        note.window.makeFirstResponder(nil)
        note.coordinator.revealFoundText(name, in: note.textView)
        XCTAssertEqual(note.textView.selectedRange(), name)
        try await waitUntil("the photos' Markdown") { note.layOut(); return note.photos(ofRow: 0).isEmpty }
        note.window.makeFirstResponder(note.textView)
        XCTAssertNotNil(note.held)
        try await waitUntil("the photos drawn again") { note.layOut(); return note.photos(ofRow: 0).count == 3 }
    }

    func testAWordOfTheHiddenLineIsNeverSelectedAndTheWholeLineCanBe() async throws {
        let note = try await openNote(Self.row, rows: [3])
        let length = (Self.row as NSString).length
        note.edit(at: length)
        note.textView.selectWord(nil)
        XCTAssertEqual(note.textView.selectedRange().length, length, "A part of the line, reached from beside it, is all of it.")
        let keys: [(cursor: Int, extend: (NSTextView) -> Void)] = [(0, { view in view.moveRightAndModifySelection(nil) }),
                                                                   (length, { view in view.moveLeftAndModifySelection(nil) })]
        for (cursor, extend) in keys {
            note.textView.setSelectedRange(NSRange(location: cursor, length: 0))
            XCTAssertNotNil(note.held)
            extend(note.textView)
            XCTAssertNil(note.held)
            XCTAssertEqual(note.textView.selectedRange(), NSRange(location: 0, length: length))
        }
    }

    /// Dictation and assistive apps select the letter before the cursor and write over it: all the photos of the line went.
    func testAnAssistiveAppThatTakesALetterBackTakesNoPhoto() async throws {
        let note = try await openNote(Self.note, rows: [3])
        note.edit(at: (Self.note as NSString).range(of: Self.row).location)
        note.textView.moveRight(nil)
        let held = try XCTUnwrap(note.held)
        XCTAssertEqual(held.gap.index, 1)
        note.textView.setAccessibilitySelectedTextRange(NSRange(location: held.location - 1, length: 1))
        note.textView.setAccessibilitySelectedText("")
        XCTAssertEqual(note.textView.string, Self.note)
        XCTAssertEqual(note.held, held)
        note.textView.setAccessibilitySelectedText("Dictated")
        XCTAssertEqual(note.textView.string, Self.split(around: "Dictated"))
    }

    /// As when another window, or another device, adds a line above the photos while the cursor lies below them.
    func testTextChangedElsewhereLeavesTheCursorWhereItStands() async throws {
        let note = try await openNote(Self.note, rows: [3])
        let below = PictureGap(index: 3, cursorPlace: .below), end = ("Text before.\n\n\(Self.row)" as NSString).length
        note.coordinator.standBetweenPictures(in: below, at: end, of: note.textView)
        note.session.text = "New line\n" + Self.note
        note.coordinator.showTextFromElsewhere(in: note.textView)
        XCTAssertEqual(note.textView.string, "New line\n" + Self.note)
        XCTAssertEqual(note.held?.gap, below)
        XCTAssertEqual(note.textView.selectedRange().location, end + 9)
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0).count, 3)
    }

    /// The lines are moved by Graphite itself, which selects only once it is done.
    func testPhotosMovedWithTheirLineStayPhotosWithTheCursorBesideThem() async throws {
        let note = try await openNote("First\n\(Self.row)\nLast\n", rows: [3])
        note.edit(at: 6)
        XCTAssertTrue(note.coordinator.runKeyCommand(.moveLinesUp, in: note.textView))
        XCTAssertEqual(note.session.text, "\(Self.row)\nFirst\nLast\n")
        XCTAssertEqual(note.held?.gap.index, 0)
        XCTAssertFalse(note.coordinator.styling.revealsMarkupAtSelection)
    }

    func testPhotosJustAddedLeaveTheCursorBelowThem() async throws {
        let note = try await openNote("Text\n\nMore\n", rows: [])
        note.session.isEditorAttached = true
        note.edit(at: 4)
        note.session.insertBlock(Self.row)
        _ = note.coordinator.applyPendingInsertions(to: note.textView)
        XCTAssertEqual(note.session.text, "Text\n\(Self.row)\n\nMore\n")
        XCTAssertEqual(note.textView.selectedRange(), NSRange(location: ("Text\n\(Self.row)\n" as NSString).length, length: 0), "The empty line below")
        try await waitUntil("the photos drawn") { note.layOut(); return note.photos(ofRow: 0).count == 3 }
    }

    // MARK: Helpers

    @MainActor
    private final class PhotoNote {
        let coordinator: NativeMarkdownEditor.Coordinator
        let textView: MarkdownMacTextView
        let window: SilentKeyWindow
        private var eventNumber = 0

        var session: MarkdownSession { coordinator.session }
        var held: PictureGridCaret.Held? { coordinator.pictureGridCaret.held }

        init(coordinator: NativeMarkdownEditor.Coordinator, textView: MarkdownMacTextView, window: SilentKeyWindow) {
            self.coordinator = coordinator
            self.textView = textView
            self.window = window
        }

        private var rowViews: [RenderedBlockHostingView] {
            textView.subviews.compactMap { view in view as? RenderedBlockHostingView }.filter { view in
                let frames = view.blockMenu?.context.drawnPictures?.frames ?? []
                return !view.isHidden && !frames.isEmpty && frames.allSatisfy { picture in picture.frame.width > 20 }
            }.sorted { first, second in first.frame.minY < second.frame.minY }
        }

        /// Where the photos of a line are drawn, in the text view.
        func photos(ofRow row: Int) -> [CGRect] {
            let views = rowViews
            guard views.indices.contains(row) else { return [] }
            return views[row].blockMenu?.context.drawnPictures?.frames.map { picture in textView.convert(picture.frame, from: views[row]) } ?? []
        }

        func context(ofRow row: Int) throws -> RenderedBlockMenuContext { try XCTUnwrap(rowViews[row].blockMenu?.context) }

        func cursorFrame() throws -> CGRect {
            try XCTUnwrap(coordinator.pictureGridCaretFrame(at: textView.selectedRange().location, in: textView))
        }

        func systemCursorFrame() throws -> CGRect {
            textView.convert(window.convertFromScreen(textView.firstRect(forCharacterRange: textView.selectedRange(), actualRange: nil)), from: nil)
        }

        func edit(at location: Int) { textView.setSelectedRange(NSRange(location: location, length: 0)) }
        func type(_ text: String) { textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }

        /// A click on the text view, whose tracking of the pointer ends with the release already waiting.
        func click(at point: CGPoint) throws {
            eventNumber += 1
            let events = try [NSEvent.EventType.leftMouseDown, .leftMouseUp].map { type in
                try XCTUnwrap(NSEvent.mouseEvent(with: type, location: textView.convert(point, to: nil), modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                                 eventNumber: eventNumber, clickCount: 1, pressure: 1))
            }
            NSApp.postEvent(events[1], atStart: true)
            textView.mouseDown(with: events[0])
        }

        /// A click in the photos' own view, beside or between them.
        func clickInBlock(at point: CGPoint) async throws {
            let view = try XCTUnwrap(rowViews.first), before = held
            try XCTUnwrap(view.blockMenu?.context.placeCaretBesidePicture)(view.convert(point, from: textView))
            try await waitUntil("the cursor beside the photos") { self.held != before }
        }

        func layOut() {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }

        /// The styling that follows a change of selection waits for the next turns of the main thread.
        func settle() async throws {
            for _ in 0..<5 {
                await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
                layOut()
            }
        }
    }

    /// Opens `text` once its lines of photos are drawn, `rows` giving how many photos each has.
    private func openNote(_ text: String, rows: [Int], height: CGFloat = 500) async throws -> PhotoNote {
        let vault = try TemporaryVault.make(prefix: "Vault", for: self).root
        try Data(text.utf8).write(to: vault.appendingPathComponent("Note.md"))
        for name in ["One.png", "Two.png", "Three.png"] { try writePicture(named: name, in: vault) }
        let store = VaultStore(root: vault), path = try VaultPath("Note.md")
        let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        var configuration = EditorConfiguration()
        configuration.mode = .livePreview
        let coordinator = NativeMarkdownEditor.Coordinator(session: session, configuration: configuration)
        coordinator.environment = LivePreviewEnvironment(root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 1,
                                                         resolve: { target, _ in try? VaultPath(target) }, open: { _ in }, follow: { _, _ in },
                                                         updateProperties: nil)
        let scrollView = MarkdownMacTextView.makeScrollableTextView()
        let textView = try XCTUnwrap(scrollView.documentView as? MarkdownMacTextView)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.textContainerInset = CGSize(width: 32, height: 32)
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.delegate = coordinator
        coordinator.connect(textView)
        coordinator.restyleEverything(in: textView)
        let window = SilentKeyWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: height), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.claimsKeyboard = true
        windows.append(window)
        window.contentView = scrollView
        window.makeFirstResponder(textView)
        scrollView.frame = NSRect(x: 0, y: 0, width: 700, height: height)
        textView.frame.size.width = 700
        let note = PhotoNote(coordinator: coordinator, textView: textView, window: window)
        try await waitUntil("the photos drawn") {
            note.layOut()
            return rows.indices.allSatisfy { row in note.photos(ofRow: row).count == rows[row] }
        }
        try await note.settle()
        return note
    }

    private func writePicture(named name: String, in vault: URL) throws {
        let width = 600, height = 400
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.1, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let picture = try XCTUnwrap(context.makeImage())
        try XCTUnwrap(NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])).write(to: vault.appendingPathComponent(name))
    }
}
#endif
