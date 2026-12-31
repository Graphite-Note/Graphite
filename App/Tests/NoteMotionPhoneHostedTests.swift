/**
 * File: NoteMotionPhoneHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: What a note shows between two states on the iPhone and the iPad: the written note until the reading view has
 *              its text, a page that stays where it is as the keyboard rises, and one picture of a row lifted alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 31/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class NoteMotionPhoneHostedTests: XCTestCase {
    private static let longNote = "# Walk\n\n" + (1...60).map { number in "Paragraph \(number) of the walk beside the river." }.joined(separator: "\n\n") + "\n"

    // MARK: Live Preview to reading

    /// The page was blank for about 0.2 s: the editor went at once, and the reading view shows its text only once it has
    /// built and placed it.
    func testTheWrittenNoteStaysOnThePageUntilTheReadingViewHasItsText() async throws {
        let hosted = try await HostedNoteEditor.open(Self.longNote, for: self)
        hosted.editor.setContentOffset(CGPoint(x: 0, y: 600), animated: false)
        hosted.editor.layoutIfNeeded()
        XCTAssertFalse(hosted.session.editorPicture.isShown)
        hosted.session.viewMode = .reading
        XCTAssertTrue(hosted.session.editorPicture.isShown, "The picture is there in the switch itself.")
        let picture = try XCTUnwrap(hosted.session.editorPicture.picture)
        let editorFrame = hosted.editor.convert(hosted.editor.bounds, to: nil), statusBarHeight = try XCTUnwrap(hosted.editor.window).safeAreaInsets.top
        XCTAssertEqual(picture.frameInWindow.minY, max(editorFrame.minY, statusBarHeight), accuracy: 0.5,
                       "The strip behind the status bar, whose blur is copied as black, is left out.")
        XCTAssertEqual(picture.frameInWindow.maxY, editorFrame.maxY, accuracy: 0.5)
        try await waitUntil("the picture is on the page") { picture.view.window != nil }
        XCTAssertEqual(picture.view.convert(picture.view.bounds, to: nil).minY, picture.frameInWindow.minY, accuracy: 0.5, "Where the editor stood.")
        try await waitUntil("the reading view has its text") { !hosted.session.editorPicture.isShown }
        try await waitUntil("the picture is gone") { picture.view.window == nil }
        XCTAssertNotNil(hosted.session.readingPosition.switchSnapshot()?.topLocation, "The reading view shows the note's text as the picture goes.")
    }

    func testAnEmptyNoteAndASwitchBackLeaveNoPicture() async throws {
        let hosted = try await HostedNoteEditor.open("", for: self)
        hosted.session.viewMode = .reading
        try await waitUntil("nothing to wait for in an empty note") { !hosted.session.editorPicture.isShown }
        hosted.session.viewMode = .livePreview
        hosted.session.viewMode = .reading
        hosted.session.viewMode = .livePreview
        XCTAssertFalse(hosted.session.editorPicture.isShown)
    }

    // MARK: The keyboard

    /// A tap below the text of a note that fits scrolled it under the bar; and the text below the cursor was blank while
    /// the keyboard rose, the text view having taken its small height at once.
    func testAShortNoteStaysWhereItIsAsTheKeyboardRises() async throws {
        let hosted = try await HostedNoteEditor.open("# Short\n\nOne line.\n\nAnother line.\n", for: self)
        // Counted twice on iPhone Duo, whose status bar moved the note by 24 points.
        XCTAssertEqual(hosted.editor.adjustedContentInset, hosted.editor.contentInset, "Each bar counts once.")
        let offset = hosted.editor.contentOffset, height = hosted.editor.bounds.height
        hosted.editor.selectedRange = NSRange(location: (hosted.editor.text as NSString).length, length: 0)
        hosted.editor.beginEditing()
        // With a hardware keyboard connected the simulator shows none, or only the bar over it.
        try await expectThroughout(seconds: 1, "the page stays") {
            // The iPad's note ends above the keyboard.
            let keepsItsHeight = UIDevice.current.userInterfaceIdiom == .pad || abs(hosted.editor.bounds.height - height) < 1
            let stays = abs(hosted.editor.contentOffset.y - offset.y) < 1 && keepsItsHeight
            if !stays { XCTFail("Offset \(offset.y) became \(hosted.editor.contentOffset.y), height \(height) became \(hosted.editor.bounds.height).") }
            return stays
        }
    }

    /// SwiftUI counted the bar above the keyboard twice: the note kept 56 points too much room and moved up for it.
    func testAnotherNoteWrittenInAsTheKeyboardGoesDownHasOnlyTheKeyboardBelowIt() async throws {
        let keyboard = KeyboardFrameReader(), otherText = "# Other\n\nOne line.\n\nAnother line.\n"
        let hosted = try await HostedNoteEditor.open("# Short\n\nOne line.\n", otherNotes: ["Other.md": otherText], for: self)
        func keyboardRoom() -> CGFloat {
            hosted.window.bounds.maxY - hosted.window.convert(keyboard.frame, from: hosted.window.screen.coordinateSpace).minY
        }
        try await showKeyboard(of: hosted.editor) { !keyboard.frame.isNull && !keyboard.isMoving && keyboardRoom() > 0 }
        await hosted.workspace.open(try VaultPath("Other.md"), placement: .currentTab)
        var shown: MarkdownTextView?
        try await waitUntil("the other note's editor") {
            shown = ReleaseVaultViews.noteTextView(in: hosted.window)
            return shown?.text == otherText
        }
        let other = try XCTUnwrap(shown)
        try await waitUntil("the keyboard begins to go down") { keyboard.isMoving }
        other.selectedRange = NSRange(location: (otherText as NSString).length, length: 0)
        let offset = other.contentOffset.y
        other.beginEditing()
        // On a closed iPhone Duo the last line then counted as covered, though it stands above the keyboard.
        try await expectThroughout(seconds: 1, "the page stays") { abs(other.contentOffset.y - offset) < 1 }
        // The iPad's note ends above the keyboard.
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            return try await waitUntil("the keyboard has come back") { !keyboard.isMoving && other.isFirstResponder }
        }
        // Looked at together: on a busy Mac the old keyboard's leaving is told late, and the keyboard can stand before the
        // layout that takes in its room.
        try await waitUntil("the keyboard has come back and the note keeps its room", timeoutSeconds: 5) {
            !keyboard.isMoving && keyboardRoom() > 0 && abs(other.contentInset.bottom - keyboardRoom()) <= 1
        }
        XCTAssertEqual(other.contentInset.bottom, keyboardRoom(), accuracy: 1, "No more room below than the keyboard and its bar take.")
    }

    /// Starts editing until the keyboard is on screen. A simulator that has run other tests can give the editor the keys and
    /// show no keyboard, whose hidden frame is told all the same; asking again brings it.
    private func showKeyboard(of editor: MarkdownTextView, until isShown: () -> Bool) async throws {
        for _ in 0..<3 {
            editor.beginEditing()
            let deadline = Date.now.addingTimeInterval(3)
            try await waitUntil("the keyboard shows or the time to ask again comes") { isShown() || Date.now >= deadline }
            if isShown() { return }
            editor.resignFirstResponder()
        }
        XCTFail("No keyboard showed, so it cannot go down.")
    }

    /// The system scrolls to the cursor by itself too, and the note stood 56 points higher than the keyboard needs.
    func testTheSystemsScrollForARoomCountedTwiceIsTakenBack() async throws {
        // The iPad's note ends above the keyboard.
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let hosted = try await HostedNoteEditor.open(Self.longNote, for: self)
        let editor = hosted.editor
        let low = try XCTUnwrap(editor.closestPosition(to: CGPoint(x: 60, y: editor.contentOffset.y + editor.bounds.height - 90)))
        editor.selectedTextRange = editor.textRange(from: low, to: low)
        editor.beginEditing()
        try await waitUntil("the note has risen above the keyboard") {
            editor.contentInset.bottom > 200 && editor.contentOffset.y > 100
        }
        // The scroll ends meanwhile, and so do the 0.2 seconds in which it can be taken back.
        try await expectThroughout(seconds: 1, "the note is written in") { editor.isFirstResponder }
        let offset = editor.contentOffset.y, room = editor.contentInset.bottom
        editor.contentInset.bottom = room + 56
        editor.scrollRectToVisible(editor.caretRect(for: low), animated: false)
        XCTAssertGreaterThan(editor.contentOffset.y, offset + 20, "The cursor was not in sight above so much room.")
        editor.contentInset.bottom = room
        editor.keyboardRoomDidChange(from: room + 56)
        XCTAssertEqual(editor.contentOffset.y, offset, accuracy: 1, "Where the cursor is in sight above the keyboard.")
    }

    // MARK: One picture of a row

    /// A row of two photos is a grid on the phone, whose squares told the block nothing of themselves: the menu lifted
    /// the whole row, and the drag from it a white square.
    func testAPhotoOfAGridIsLiftedAlone() async throws {
        let hosted = try await HostedNoteEditor.open("Then two.\n\n![[Red.png]] ![[Blue.png]]\n\nText after.\n",
                                                     pictures: ["Red.png": Self.picture(of: .red), "Blue.png": Self.picture(of: .blue)], for: self)
        var row: UIView?
        try await waitUntil("the grid says where its squares are") {
            row = hosted.editor.subviews.first { view in self.pictures(of: view).count == 2 && self.pictures(of: view).allSatisfy { picture in picture.shownImage != nil } }
            return row != nil
        }
        let grid = try XCTUnwrap(row)
        let blue = try XCTUnwrap(pictures(of: grid).last)
        let press = CGPoint(x: blue.frame.midX, y: blue.frame.midY)
        let menu = try XCTUnwrap(RenderedBlockEditSourceMenu.installed(on: grid))
        XCTAssertGreaterThan(menu.context.items(at: press).count, 0, "The picture's commands are in the menu.")
        let configuration = UIContextMenuConfiguration(identifier: NSValue(cgPoint: press), previewProvider: nil, actionProvider: nil)
        let underMenu = try XCTUnwrap(menu.pressedPicturePreview(in: grid, for: configuration), "The picture alone is lifted under its menu.")
        XCTAssertEqual(underMenu.view.bounds.width, blue.frame.width, accuracy: 1)

        // As the system leaves the row when a drag starts from the menu: hidden.
        grid.alpha = 0
        defer { grid.alpha = 1 }
        let lifted = try XCTUnwrap(LiftedPictureImage.image(in: blue.frame, of: grid, size: CGSize(width: 40, height: 40)))
        let color = try Self.middleColor(of: lifted)
        XCTAssertGreaterThan(color.blue, 200, "The blue picture, not a white square.")
        XCTAssertLessThan(color.red, 80)
        let moving = try XCTUnwrap(hosted.coordinator).embedMoving
        XCTAssertTrue(moving.beginMove(at: press, in: grid))
        guard case .pictureInRow? = moving.move?.moved else { return XCTFail("One picture of the row is moved.") }
        XCTAssertNotNil(moving.draggedPreview(of: grid), "A small photo too has its picture under the finger.")
        moving.endMove()
    }

    /// Edit Source, or a sort, chosen on a picture in a table takes the table away while the menu closes, and the system then
    /// asks where the lifted picture goes back to: told a table that had left the window, it stopped the app.
    func testACommandThatReplacesATableLeavesItsPictureNothingToGoBackTo() async throws {
        for command in ["Sort by column (A to Z)", nil] {
            let hosted = try await HostedNoteEditor.open("| Plant | Picture |\n| --- | --- |\n| Hedge | ![[Red.png\\|80]] |\n| Tulip | ![[Blue.png\\|80]] |\n",
                                                         pictures: ["Red.png": Self.picture(of: .red), "Blue.png": Self.picture(of: .blue)], for: self)
            var shownTable: UIView?
            try await waitUntil("the table's two pictures") {
                hosted.editor.layoutIfNeeded()
                shownTable = hosted.editor.subviews.first { view in self.pictures(of: view).count == 2 }
                return shownTable != nil
            }
            let table = try XCTUnwrap(shownTable)
            let menu = try XCTUnwrap(RenderedBlockEditSourceMenu.installed(on: table))
            let frame = try XCTUnwrap(pictures(of: table).last?.frame)
            let press = CGPoint(x: frame.midX, y: frame.midY)
            let configuration = UIContextMenuConfiguration(identifier: NSValue(cgPoint: press), previewProvider: nil, actionProvider: nil)
            XCTAssertNotNil(menu.pressedPicturePreview(in: table, for: configuration), "The picture is lifted alone.")
            if let command {
                try XCTUnwrap(menu.context.items(at: press).first { item in item.title == command }?.action)()
            } else {
                menu.revealSource()
            }
            try await expectThroughout(seconds: 0.3, "a picture goes back to its table only while the table is shown") {
                menu.pressedPicturePreview(in: table, for: configuration) == nil || table.window != nil
            }
        }
    }

    /// Drawing the lifted copy can itself take the view away: SwiftUI applies a waiting edit then.
    func testAViewThatLeavesWhileItsPictureIsCopiedLiftsNothing() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let view = LeavingWhenDrawnView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.addSubview(view)
        XCTAssertNotNil(view.window)
        XCTAssertNil(LiftedPictureImage.liftedView(of: CGRect(x: 10, y: 10, width: 50, height: 50), in: view))
        XCTAssertNil(view.window)
    }

    private final class LeavingWhenDrawnView: UIView {
        override func draw(_ layer: CALayer, in context: CGContext) { removeFromSuperview() }
        override func draw(_ rect: CGRect) {}
    }

    private func pictures(of view: UIView) -> [ZoomablePictureFrame] {
        RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.frames ?? []
    }

    private static func picture(of color: UIColor) throws -> Data {
        try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
        }.pngData())
    }

    private static func middleColor(of image: UIImage) throws -> (red: UInt8, blue: UInt8) {
        let pixels = try XCTUnwrap(image.cgImage)
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(pixels, in: CGRect(x: -pixels.width / 2, y: -pixels.height / 2, width: pixels.width, height: pixels.height))
        let bytes = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: 4)
        return (bytes[0], bytes[2])
    }
}

/// Where the keyboard stands on the screen, its bar included, and whether it is on its way.
@MainActor
private final class KeyboardFrameReader: NSObject {
    private(set) var frame = CGRect.null
    private(set) var isMoving = false

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(keyboardWillMove), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardDidMove(_:)), name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
    }

    @objc private func keyboardWillMove() { isMoving = true }

    @objc private func keyboardDidMove(_ notification: Notification) {
        isMoving = false
        frame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .null
    }
}
#endif
