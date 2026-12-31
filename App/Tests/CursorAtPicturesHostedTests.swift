/**
 * File: CursorAtPicturesHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: A cursor that comes to a line of photos stands beside them, and the photos and the page stay as they are: after a
 *              finger's tap in the page around them, an arrow key, and photos just added.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
 */
#if os(iOS)
import XCTest
@testable import GraphiteCore
@testable import GraphiteUI

/// Docs/Inline-images-todo.md section 6. The taps are touches on the text view, whose own tap puts the cursor in the photos'
/// line: the photos then all became as wide as the column, with a source among them, and the note scrolled away.
@MainActor
final class CursorAtPicturesHostedTests: XCTestCase {
    /// The iPad draws photos without a size as wide as the column, so there they get one that keeps two rows on the screen.
    private static let row = photos(["One", "Two", "Three", "Four", "Five"])
    private static let secondRow = photos(["Two", "One"])
    private static func photos(_ names: [String]) -> String {
        names.map { name in UIDevice.current.userInterfaceIdiom == .phone ? "![[\(name).png]]" : "![[\(name).png|100]]" }.joined(separator: " ")
    }

    func testATapInTheEmptyPageUnderTheLastPhotosWritesBelowThem() async throws {
        let note = try await openNote("Text before.\n\n\(Self.row)", rows: [5])
        let photos = note.photos(ofRow: 0)
        try await note.tap(at: CGPoint(x: photos[0].midX, y: photos[4].maxY + 60))
        try await waitUntil("the cursor below the photos") { note.held?.gap == PictureGap(index: 5, cursorPlace: .below) }
        try await note.waitUntilStillAtTheKeyboard()
        XCTAssertEqual(note.photos(ofRow: 0), photos, "The photos stay as they are, where they are.")
        let standing = try note.cursorFrame(), editor = note.editor
        XCTAssertLessThanOrEqual(standing.maxY, editor.bounds.maxY - editor.adjustedContentInset.bottom, "The keyboard leaves the cursor in sight.")
        XCTAssertGreaterThan(standing.minY, photos[4].maxY)
        XCTAssertLessThan(standing.height, 40)
        note.editor.insertText("x")
        XCTAssertEqual(note.session.text, "Text before.\n\n\(Self.row)\n\nx")
        try await waitUntil("the photos still drawn") { note.photos(ofRow: 0) == photos }
        try await note.settle()
        let written = try note.cursorFrame()
        XCTAssertEqual(written.midY, standing.midY, accuracy: 1, "The letter is written where the cursor stood.")
        XCTAssertEqual(written.height, standing.height, accuracy: 3)
    }

    func testATapRightAboveTheFirstPhotosOfANoteWritesAboveThem() async throws {
        let note = try await openNote("\(Self.row)\nText right under.\n", rows: [5])
        let photos = note.photos(ofRow: 0)
        try await note.tap(at: CGPoint(x: photos[1].midX, y: photos[1].minY - 13))
        try await waitUntil("the cursor above the photos") { note.held?.gap == PictureGap(index: 0, cursorPlace: .above) }
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0), photos)
        let cursor = try note.cursorFrame()
        XCTAssertLessThan(cursor.maxY, photos[0].minY)
        XCTAssertGreaterThan(cursor.width, cursor.height, "It lies between the title and the photos.")
        XCTAssertEqual(note.areSystemCursorsHidden, [true], "Only the cursor that lies flat is seen.")
        note.editor.insertText("x")
        XCTAssertEqual(note.session.text, "x\n\n\(Self.row)\nText right under.\n")
        try await note.settle()
        XCTAssertEqual(note.areSystemCursorsHidden, [false], "The line has the system's cursor again.")
    }

    func testATapInTheMarginBesideThePhotosStandsBesideTheNearest() async throws {
        let note = try await openNote("\(Self.row)\nText right under.\n", rows: [5])
        let photos = note.photos(ofRow: 0)
        try await note.tap(at: CGPoint(x: note.editor.bounds.width - 6, y: photos[2].midY))
        try await waitUntil("the cursor beside the photos") { note.held != nil }
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0), photos)
        let gapIndex = try XCTUnwrap(note.held?.gap.index)
        XCTAssertGreaterThan(gapIndex, 0)
        XCTAssertEqual(photos[max(gapIndex, 1) - 1].midY, photos[2].midY, accuracy: 1, "Beside a photo of the row tapped, not after the last one.")
    }

    /// The system says nothing of a tap that leaves the selection as it is, and all the margin is the end of the hidden line.
    func testATapInTheMarginMovesTheCursorThatStandsBelowThePhotosAlready() async throws {
        let note = try await openNote("\(Self.row)\nText right under.\n", rows: [5])
        let photos = note.photos(ofRow: 0), margin = note.editor.bounds.width - 6
        note.edit(at: 0)
        note.coordinator.standBetweenPictures(in: PictureGap(index: 5, cursorPlace: .below), at: (Self.row as NSString).length, of: note.editor)
        try await note.settle()
        try await note.tap(at: CGPoint(x: margin, y: photos[2].midY))
        try await waitUntil("the cursor beside the photo of the row tapped") { note.held?.gap.cursorPlace == .afterPicture }
        try await note.settle()
        let cursor = try note.cursorFrame(), photo = photos[(note.held?.gap.index ?? 1) - 1]
        XCTAssertEqual(cursor.midY, photo.midY, accuracy: 1)
        XCTAssertGreaterThan(cursor.minX, photo.maxX - 1)
        XCTAssertLessThanOrEqual(abs(photo.midY - photos[2].midY), 1, "The row tapped, not the last one.")
        XCTAssertEqual(note.photos(ofRow: 0), photos)
    }

    /// A photo that is not there tells no frame, as one still loading. The iPad then took the whole row for each of the three, and
    /// the cursor stood at the end of the row whatever photo it was beside.
    func testAPhotoThatIsNotThereStillHasAPlaceForTheCursor() async throws {
        let row = Self.photos(["One", "Gone", "Two"])
        let note = try await openNote("Text before.\n\n\(row)\n\nText after.\n", rows: [2])
        let photos = note.photos(ofRow: 0), start = ("Text before.\n\n" as NSString).length
        note.edit(at: 0)
        func cursor(afterPhoto count: Int) async throws -> CGRect {
            let location = try XCTUnwrap(PictureGap.locations(onLineAt: start, in: note.session.text as NSString))[count]
            note.coordinator.standBetweenPictures(in: PictureGap(index: count, cursorPlace: .afterPicture), at: location, of: note.editor)
            try await note.settle()
            return try note.cursorFrame()
        }
        let afterOne = try await cursor(afterPhoto: 1), afterGone = try await cursor(afterPhoto: 2), afterTwo = try await cursor(afterPhoto: 3)
        XCTAssertEqual(afterOne.midX, photos[0].maxX + PictureGridLayout.spacing / 2, accuracy: 1)
        XCTAssertEqual(afterOne.midY, photos[0].midY, accuracy: 1)
        XCTAssertNotEqual(afterGone.midX, afterOne.midX, accuracy: 20)
        XCTAssertNotEqual(afterGone, afterTwo)
        XCTAssertEqual(afterTwo.midX, photos[1].maxX + PictureGridLayout.spacing / 2, accuracy: 1)
        XCTAssertEqual(afterTwo.midY, photos[1].midY, accuracy: 1)
        // A tap at the left of the third photo goes between it and the missing one, not to the end of the line.
        try note.context(ofRow: 0).placeCaretBesidePicture?(note.pointInBlock(ofRow: 0, x: photos[1].minX - 1, y: photos[1].midY))
        try await note.settle()
        XCTAssertEqual(note.held?.gap.index, 2)
    }

    /// TextKit leaves the last line's spacing out of the text's height, and the photos stand in it.
    func testANoteThatEndsWithPhotosScrollsAsFarBelowThemAsBelowText() async throws {
        let note = try await openNote("Text before.\n\n\(Self.row)", rows: [5])
        let editor = note.editor, photos = note.photos(ofRow: 0)
        let room = EditorRoomBelowText.height(forVisibleHeight: editor.bounds.height - editor.contentInset.bottom)
        XCTAssertGreaterThanOrEqual(editor.contentSize.height, photos[4].maxY + room)
        XCTAssertLessThan(editor.contentSize.height, photos[4].maxY + room + 20)
    }

    /// The system scrolls to the cursor's place in the text once the keyboard is up. It is hidden at the top of the photos, which
    /// may be far above the cursor below them.
    func testTheSystemsScrollToTheCursorKeepsTheOneBelowThePhotosInSight() async throws {
        let lines = (1...80).map { number in "Line \(number)" }.joined(separator: "\n")
        let note = try await openNote("Text right above.\n![[One.png]]\n\(lines)\n", rows: [1])
        let photo = note.photos(ofRow: 0)[0], editor = note.editor
        note.edit(at: ("Text right above.\n![[One.png]]" as NSString).length)
        XCTAssertEqual(note.held?.gap, PictureGap(index: 1, cursorPlace: .below))
        try await note.settle()
        editor.contentOffset.y = photo.midY - editor.adjustedContentInset.top
        try await note.settle()
        let offset = editor.contentOffset.y
        editor.scrollRectToVisible(CGRect(x: photo.minX, y: note.blockTop(ofRow: 0), width: 0.01, height: 0.01), animated: false)
        XCTAssertEqual(editor.contentOffset.y, offset, accuracy: 0.5)
        // It asks for 40 points around the cursor, which stands clear of the bar with less.
        let cursor = try note.cursorFrame()
        editor.contentOffset.y = cursor.minY - 20 - editor.adjustedContentInset.top
        try await note.settle()
        let offsetNearBar = editor.contentOffset.y
        editor.scrollRectToVisible(cursor.insetBy(dx: 0, dy: -40), animated: false)
        XCTAssertEqual(editor.contentOffset.y, offsetNearBar, accuracy: 0.5)
    }

    /// The keyboard takes a moment to come, and the page is laid out meanwhile: the photos the cursor was left in were gone for it.
    func testPhotosTheCursorWasLeftInStayDrawnWhileTheKeyboardComes() async throws {
        let note = try await openNote("Text before.\n\n\(Self.row)", rows: [5])
        note.edit(at: note.editor.textStorage.length)
        try await note.settle()
        note.editor.resignFirstResponder()
        try await note.settle()
        let photos = note.photos(ofRow: 0)
        XCTAssertEqual(photos.count, 5)
        note.editor.beginEditing()
        note.editor.setNeedsLayout()
        XCTAssertEqual(note.photos(ofRow: 0), photos)
        try await note.settle()
        XCTAssertEqual(note.held?.gap.index, 5)
        XCTAssertEqual(note.photos(ofRow: 0), photos)
    }

    func testBetweenTwoRowsRightUnderEachOtherTheCursorLiesBetweenThem() async throws {
        let note = try await openNote("\(Self.row)\n\(Self.secondRow)\nText right under.\n", rows: [5, 2])
        let rows = [note.photos(ofRow: 0), note.photos(ofRow: 1)]
        try note.context(ofRow: 0).placeCaretBesidePicture?(note.pointInBlock(ofRow: 0, x: rows[0][3].midX, y: rows[0][3].maxY + 3))
        try await note.settle()
        XCTAssertEqual(note.held?.gap, PictureGap(index: 5, cursorPlace: .below))
        XCTAssertEqual([note.photos(ofRow: 0), note.photos(ofRow: 1)], rows)
        let cursor = try note.cursorFrame()
        XCTAssertGreaterThan(cursor.minY, rows[0][4].maxY)
        XCTAssertLessThan(cursor.maxY, rows[1][0].minY)
        note.editor.insertText("x")
        XCTAssertEqual(note.session.text, "\(Self.row)\n\nx\n\n\(Self.secondRow)\nText right under.\n")
    }

    func testArrowKeysGoFromTheTextThroughEveryGapAndOut() async throws {
        let text = "Text\n\(Self.row)\nEnd\n"
        let note = try await openNote(text, rows: [5])
        note.edit(at: 4)
        let photos = note.photos(ofRow: 0)
        var gaps: [Int] = []
        for _ in 0..<6 {
            note.coordinator.run(.key(.moveCursor(.right)), in: note.editor)
            gaps.append(try XCTUnwrap(note.held?.gap.index))
        }
        XCTAssertEqual(gaps, [0, 1, 2, 3, 4, 5])
        note.coordinator.run(.key(.moveCursor(.right)), in: note.editor)
        XCTAssertNil(note.held)
        XCTAssertEqual(note.editor.selectedRange, NSRange(location: (text as NSString).range(of: "End").location, length: 0))
        note.coordinator.run(.key(.moveCursor(.left)), in: note.editor)
        XCTAssertEqual(note.held?.gap.index, 5)
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0), photos)
        XCTAssertEqual(note.session.text, text)
    }

    /// Photos written one under another, each as wide as the column, are lines of photos too.
    func testPhotosEachOnTheirOwnLineStayPhotosAsTheCursorComes() async throws {
        let text = "Text right above.\n![[One.png|200]]\n![[Two.png|200]]\nText right under.\n"
        let note = try await openNote(text, rows: [1, 1])
        let rows = [note.photos(ofRow: 0), note.photos(ofRow: 1)]
        note.edit(at: (text as NSString).range(of: "![[Two").location)
        XCTAssertEqual(note.held?.gap, PictureGap(index: 0, cursorPlace: .above))
        try await note.settle()
        XCTAssertEqual([note.photos(ofRow: 0), note.photos(ofRow: 1)], rows)
        note.editor.insertText("x")
        XCTAssertEqual(note.session.text, "Text right above.\n![[One.png|200]]\n\nx\n\n![[Two.png|200]]\nText right under.\n")
    }

    func testPhotosJustAddedLeaveTheCursorBelowThem() async throws {
        let note = try await openNote("Text\n\nMore\n", rows: [])
        note.edit(at: 4)
        note.session.insertBlock(Self.row)
        try await waitUntil("the photos in the note") { note.session.text == "Text\n\(Self.row)\n\nMore\n" }
        try await waitUntil("the photos drawn") { note.photos(ofRow: 0, count: 5).count == 5 }
        XCTAssertEqual(note.editor.selectedRange, NSRange(location: ("Text\n\(Self.row)\n" as NSString).length, length: 0), "The empty line below")
        let last = try await openNote("Text", rows: [])
        last.edit(at: 4)
        last.session.insertBlock(Self.row)
        try await waitUntil("the photos in the note") { last.session.text == "Text\n\(Self.row)\n" }
        try await waitUntil("the photos drawn") { last.photos(ofRow: 0, count: 5).count == 5 }
        XCTAssertEqual(last.editor.selectedRange.location, last.editor.textStorage.length)
    }

    func testEditSourceShowsTheMarkdownUntilTheCursorLeavesTheLine() async throws {
        let text = "Text\n\(Self.row)\nEnd\n"
        let note = try await openNote(text, rows: [5])
        try note.context(ofRow: 0).revealSource?()
        try await waitUntil("the photos' Markdown") { note.photos(ofRow: 0, count: 5).isEmpty }
        XCTAssertNil(note.held)
        note.editor.selectedRange = NSRange(location: 9, length: 0)
        XCTAssertNil(note.held, "Moving in the Markdown stays in it.")
        note.editor.selectedRange = NSRange(location: 2, length: 0)
        try await waitUntil("the photos drawn again") { note.photos(ofRow: 0, count: 5).count == 5 }
        note.editor.selectedRange = NSRange(location: 9, length: 0)
        XCTAssertNotNil(note.held)
    }

    /// The cursor has left a line also when it goes to other photos right under it.
    func testEditSourceEndsWhenTheCursorGoesToTheNextRowOfPhotos() async throws {
        let note = try await openNote("\(Self.row)\n\(Self.secondRow)\nEnd\n", rows: [5, 2])
        try note.context(ofRow: 0).revealSource?()
        try await waitUntil("the photos' Markdown") { note.photos(ofRow: 0, count: 5).isEmpty }
        note.editor.selectedRange = NSRange(location: (Self.row as NSString).length + 1, length: 0)
        XCTAssertNotNil(note.held)
        try await waitUntil("the photos drawn again") { note.photos(ofRow: 0, count: 5).count == 5 }
        note.editor.selectedRange = NSRange(location: 4, length: 0)
        XCTAssertNotNil(note.held, "The Markdown was left, and the cursor stands beside the photos.")
    }

    func testASearchThatFindsAPhotosNameShowsTheMarkdownUntilItEnds() async throws {
        let note = try await openNote("Text\n\(Self.row)\nEnd\n", rows: [5])
        let editor = note.editor, name = (note.session.text as NSString).range(of: "Two.png")
        let start = try XCTUnwrap(editor.position(from: editor.beginningOfDocument, offset: name.location))
        let end = try XCTUnwrap(editor.position(from: start, offset: name.length))
        editor.decorate(foundTextRange: try XCTUnwrap(editor.textRange(from: start, to: end)), document: nil, usingStyle: .highlighted)
        try await waitUntil("the photos' Markdown") { note.photos(ofRow: 0, count: 5).isEmpty }
        XCTAssertNil(note.held)
        editor.clearAllDecoratedFoundText()
        try await waitUntil("the photos drawn again") { note.photos(ofRow: 0, count: 5).count == 5 }
        note.edit(at: name.location)
        // The search left the cursor right there, so the tap changes no selection: the editor stands beside the photos a turn later.
        try await waitUntil("the next tap at the photos stands beside them") { note.held != nil }
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0).count, 5, "Their Markdown stays hidden.")
    }

    func testAWordOfTheHiddenLineIsNeverSelectedAndTheWholeLineCanBe() async throws {
        let note = try await openNote(Self.row, rows: [5])
        note.edit(at: 0)
        let length = (Self.row as NSString).length
        note.editor.selectedRange = NSRange(location: length - 5, length: 3)
        XCTAssertEqual(note.held?.gap.index, 5)
        XCTAssertEqual(note.editor.selectedRange, NSRange(location: length, length: 0))
        note.editor.selectedRange = NSRange(location: 0, length: length)
        XCTAssertNil(note.held)
        XCTAssertEqual(note.editor.selectedRange.length, length, "Select All")
        // Shift and an arrow key at either end: the selection grew by a letter, was taken back, and never got any further.
        for (cursor, selection) in [(0, NSRange(location: 0, length: 1)), (length, NSRange(location: length - 1, length: 1))] {
            note.editor.selectedRange = NSRange(location: cursor, length: 0)
            XCTAssertNotNil(note.held)
            note.editor.selectedRange = selection
            XCTAssertNil(note.held)
            XCTAssertEqual(note.editor.selectedRange, NSRange(location: 0, length: length))
        }
    }

    /// The line of an embed in a code block is text: nothing draws it as a photo.
    func testAnEmbedWrittenInACodeBlockIsEditedAsText() async throws {
        let text = "\(Self.secondRow)\n\n```\n![[One.png]]\n```\n"
        let note = try await openNote(text, rows: [2])
        let name = (text as NSString).range(of: "One.png]]\n```")
        note.edit(at: name.location + 3)
        XCTAssertNil(note.held)
        XCTAssertEqual(note.editor.selectedRange, NSRange(location: name.location + 3, length: 0))
        note.editor.insertText("x")
        XCTAssertEqual(note.session.text, (text as NSString).replacingCharacters(in: NSRange(location: name.location + 3, length: 0), with: "x"))
    }

    /// The cursor is on the empty line under photos just added, and a Backspace there is one key away.
    func testDeletingTheEmptyLineBesidePhotosLeavesThemAsTheyAre() async throws {
        let text = "Text\n\n\(Self.row)\n\nEnd\n", rowStart = ("Text\n\n" as NSString).length, length = (Self.row as NSString).length
        let note = try await openNote(text, rows: [5])
        note.edit(at: rowStart + length + 1)
        let photos = note.photos(ofRow: 0)
        note.editor.deleteBackward()
        XCTAssertEqual(note.session.text, "Text\n\n\(Self.row)\nEnd\n")
        XCTAssertEqual(note.held?.gap.index, 5)
        XCTAssertEqual(note.photos(ofRow: 0), photos)
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0), photos)
        // The empty line above them goes too, as a forward delete takes it.
        note.editor.selectedRange = NSRange(location: rowStart - 1, length: 1)
        note.editor.deleteBackward()
        XCTAssertEqual(note.session.text, "Text\n\(Self.row)\nEnd\n")
        XCTAssertEqual(note.held?.gap.index, 0)
        try await note.settle()
        XCTAssertEqual(note.photos(ofRow: 0).map(\.size), photos.map(\.size))
    }

    /// The touch that put the cursor under the photos says nothing about the arrow key pressed right after it.
    func testAnArrowKeyRightAfterATapMovesTheCursorOn() async throws {
        let note = try await openNote("\(Self.row)\n\nEnd\n", rows: [5])
        let photos = note.photos(ofRow: 0), below = (Self.row as NSString).length + 1
        try await note.tap(at: CGPoint(x: photos[0].midX, y: photos[4].maxY + 12))
        try await waitUntil("the cursor on the empty line") { note.editor.isFirstResponder && note.editor.selectedRange.location == below }
        note.coordinator.run(.key(.moveCursor(.left)), in: note.editor)
        XCTAssertEqual(note.held?.gap.index, 5)
        XCTAssertEqual(note.editor.selectedRange, NSRange(location: below - 1, length: 0))
    }

    /// The place behind the last photo is before the space; the key used to find no gap further on and stay there.
    func testTheRightArrowLeavesALineThatEndsWithASpace() async throws {
        let line = "Text\n\(Self.row) "
        let note = try await openNote("\(line)\nEnd\n", rows: [5])
        note.edit(at: (line as NSString).length - 1)
        XCTAssertEqual(note.held?.gap.index, 5)
        note.coordinator.run(.key(.moveCursor(.right)), in: note.editor)
        XCTAssertNil(note.held)
        XCTAssertEqual(note.editor.selectedRange, NSRange(location: (line as NSString).length + 1, length: 0))
    }

    func testTheCursorStandsBesideThePhotosAgainAfterSourceMode() async throws {
        let note = try await openNote("Text\n\(Self.row)\nEnd\n", rows: [5])
        note.edit(at: 5)
        XCTAssertNotNil(note.held)
        note.session.viewMode = .source
        try await waitUntil("the note's source") { note.held == nil && note.photos(ofRow: 0).isEmpty }
        note.editor.beginEditing()
        note.editor.selectedRange = NSRange(location: 9, length: 0)
        XCTAssertNil(note.held)
        note.session.viewMode = .livePreview
        try await waitUntil("the photos drawn") { note.photos(ofRow: 0, count: 5).count == 5 }
        XCTAssertTrue(note.editor.isFirstResponder)
        XCTAssertNotNil(note.held)
    }

    /// As when another device adds a line above the photos while the cursor lies below them.
    func testTextChangedElsewhereLeavesTheCursorWhereItStands() async throws {
        let text = "Text\n\(Self.row)\nEnd\n"
        let note = try await openNote(text, rows: [5])
        note.edit(at: 0)
        let below = PictureGap(index: 5, cursorPlace: .below)
        note.coordinator.standBetweenPictures(in: below, at: ("Text\n\(Self.row)" as NSString).length, of: note.editor)
        note.session.text = "New line\n" + text
        try await waitUntil("the new line in the editor") { note.editor.text.hasPrefix("New line") }
        try await note.settle()
        XCTAssertEqual(note.held?.gap, below)
        XCTAssertEqual(note.editor.selectedRange.location, ("New line\nText\n\(Self.row)" as NSString).length)
        XCTAssertEqual(note.photos(ofRow: 0, count: 5).count, 5)
    }

    // MARK: Helpers

    @MainActor
    private final class PhotoNote {
        let hosted: HostedNoteEditor
        let coordinator: NativeMarkdownEditor.Coordinator
        private(set) var offsetAtStart: CGFloat = 0

        var editor: MarkdownTextView { hosted.editor }
        var session: MarkdownSession { hosted.session }
        var held: PictureGridCaret.Held? { coordinator.pictureGridCaret.held }

        init(hosted: HostedNoteEditor) throws {
            self.hosted = hosted
            coordinator = try XCTUnwrap(hosted.coordinator)
            offsetAtStart = hosted.editor.contentOffset.y
        }

        /// The views of the lines of photos, from the top.
        private func rowViews(count: Int?) -> [UIView] {
            editor.layoutIfNeeded()
            return editor.subviews.filter { view in
                let frames = RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.frames ?? []
                return !view.isHidden && !frames.isEmpty && (count == nil || frames.count == count) && frames.allSatisfy { picture in picture.frame.width > 20 }
            }.sorted { first, second in first.frame.minY < second.frame.minY }
        }

        /// Where the photos of a line are drawn, in the text view.
        func photos(ofRow row: Int, count: Int? = nil) -> [CGRect] {
            let views = rowViews(count: count)
            guard views.indices.contains(row) else { return [] }
            return RenderedBlockEditSourceMenu.installed(on: views[row])?.context.drawnPictures?.frames.map { picture in
                editor.convert(picture.frame, from: views[row])
            } ?? []
        }

        func context(ofRow row: Int) throws -> RenderedBlockMenuContext {
            try XCTUnwrap(RenderedBlockEditSourceMenu.installed(on: rowViews(count: nil)[row])?.context)
        }

        func pointInBlock(ofRow row: Int, x: CGFloat, y: CGFloat) -> CGPoint {
            rowViews(count: nil)[row].convert(CGPoint(x: x, y: y), from: editor)
        }

        /// Whether the text view's own cursor is hidden, for each the system has added.
        var areSystemCursorsHidden: [Bool] { editor.subviews.filter { view in view is any UITextCursorView }.map { cursor in cursor.mask != nil } }

        /// The top of the view of a line of photos, where the line's text is hidden.
        func blockTop(ofRow row: Int) -> CGFloat { rowViews(count: nil)[row].frame.minY }

        func cursorFrame() throws -> CGRect {
            let position = try XCTUnwrap(editor.selectedTextRange?.start)
            return coordinator.pictureGridCaretFrame(at: editor.selectedRange.location, in: editor) ?? editor.caretRect(for: position)
        }

        func edit(at location: Int) {
            editor.beginEditing()
            editor.selectedRange = NSRange(location: location, length: 0)
        }

        /// A finger's tap on the text view, as `point` in its content.
        func tap(at point: CGPoint) async throws {
            XCTAssertNil(SynthesizedTouches.unavailableReason)
            await SynthesizedTouches(window: hosted.window).tap(at: hosted.windowPoint(point))
        }

        /// Waits until the keyboard is up and the note has moved for it, exactly as far as the cursor needs to stand clear of it: not
        /// at all with a hardware keyboard, or where the keyboard leaves the cursor in sight.
        func waitUntilStillAtTheKeyboard() async throws {
            var last: (offset: CGFloat, covered: CGFloat)?
            var stillSince = ContinuousClock.now
            try await waitUntil("the note moved no further than the cursor needs") {
                let now = (offset: self.editor.contentOffset.y, covered: self.editor.adjustedContentInset.bottom)
                if last.map({ last in last != now }) ?? true { (last, stillSince) = (now, .now) }
                guard let cursor = try? self.cursorFrame() else { return false }
                let needed = KeyboardRoom.offset(showing: cursor, currentOffset: self.offsetAtStart, viewHeight: self.editor.bounds.height,
                                                 coveredTop: self.editor.adjustedContentInset.top, coveredBottom: now.covered) ?? self.offsetAtStart
                return abs(now.offset - needed) < 1 && ContinuousClock.now - stillSince > .milliseconds(600)
            }
            try await settle()
        }

        /// The styling that follows the keyboard and a change of selection waits for the next turns of the main thread.
        func settle() async throws {
            for _ in 0..<5 {
                await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
                editor.layoutIfNeeded()
            }
        }
    }

    /// Opens `text` once its lines of photos are drawn, `rows` giving how many photos each has.
    private func openNote(_ text: String, rows: [Int]) async throws -> PhotoNote {
        let colors: [(String, UIColor)] = [("One.png", .systemRed), ("Two.png", .systemBlue), ("Three.png", .systemGreen), ("Four.png", .systemOrange),
                                           ("Five.png", .systemPurple)]
        var pictures: [String: Data] = [:]
        for (name, color) in colors {
            pictures[name] = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).image { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
            }.pngData()
        }
        let note = try PhotoNote(hosted: try await HostedNoteEditor.open(text, pictures: pictures, for: self))
        try await waitUntil("the photos drawn") { rows.indices.allSatisfy { row in note.photos(ofRow: row).count == rows[row] } }
        try await note.settle()
        return note
    }
}
#endif
