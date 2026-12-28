/**
 * File: NoteMotionPhoneHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: What a note shows between two states on the iPhone and the iPad: the written note until the reading view has
 *              its text, a page that stays where it is as the keyboard rises, and one picture of a row lifted alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 28/12/2026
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
            return abs(hosted.editor.contentOffset.y - offset.y) < 1 && keepsItsHeight
        }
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
#endif
