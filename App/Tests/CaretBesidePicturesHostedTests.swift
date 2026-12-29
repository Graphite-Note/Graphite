/**
 * File: CaretBesidePicturesHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: A tap beside, between, above or below the pictures of a Live Preview line puts the cursor there on the
 *              iPhone and the iPad, and what is typed next goes there; the note itself is not changed by the tap.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */
#if os(iOS)
import XCTest
@testable import GraphiteCore
@testable import GraphiteUI

/// Docs/Inline-images-todo.md section 2. SwiftUI's taps cannot be made in a hosted test, so each tap goes in where they
/// hand it over (`RenderedBlockMenuContext.placeCaretBesidePicture`), at a point measured from where the pictures are drawn.
@MainActor
final class CaretBesidePicturesHostedTests: XCTestCase {
    private static let note = """
    Text before.

    ![[Red.png|150]]

    ![[Red.png|120]]
    ![[Blue.png|120]]

    ![[Red.png|100]] ![[Blue.png|100]]

    Text after.

    """

    func testATapToTheRightOfAPictureWritesAfterIt() async throws {
        let written = try await noteAfterTyping(onLineOf: "![[Red.png|150]]", pictures: 1) { frames, bounds in
            CGPoint(x: (frames[0].maxX + bounds.maxX) / 2, y: frames[0].midY)
        }
        XCTAssertEqual(written, Self.note.replacingOccurrences(of: "![[Red.png|150]]", with: "![[Red.png|150]]typed"))
    }

    func testATapBetweenTwoPicturesOfALineWritesBetweenThem() async throws {
        let written = try await noteAfterTyping(onLineOf: "![[Red.png|100]]", pictures: 2) { frames, _ in
            CGPoint(x: frames[0].maxX + 1, y: frames[0].midY)
        }
        XCTAssertEqual(written, Self.note.replacingOccurrences(of: "![[Red.png|100]] ", with: "![[Red.png|100]]typed "))
    }

    func testATapUnderAPictureWritesOnTheEmptyLineThere() async throws {
        let written = try await noteAfterTyping(onLineOf: "![[Red.png|150]]", pictures: 1) { frames, _ in
            CGPoint(x: frames[0].midX, y: frames[0].maxY + 2)
        }
        XCTAssertEqual(written, Self.note.replacingOccurrences(of: "![[Red.png|150]]\n\n", with: "![[Red.png|150]]\ntyped\n"))
    }

    func testATapBetweenPicturesWrittenOneUnderAnotherWritesBetweenThem() async throws {
        let written = try await noteAfterTyping(onLineOf: "![[Red.png|120]]", pictures: 1) { frames, _ in
            CGPoint(x: frames[0].midX, y: frames[0].maxY - 4)
        }
        XCTAssertEqual(written, Self.note.replacingOccurrences(of: "![[Red.png|120]]\n", with: "![[Red.png|120]]typed\n"))
    }

    /// The phone's grid is two or three tiles wide; the end of its last row belongs to the last picture.
    func testATapAtTheEmptyEndOfARowOfPhotosWritesAfterTheLast() async throws {
        let row = "![[Red.png]] ![[Blue.png]] ![[Green.png]] ![[Red.png]] ![[Blue.png]]"
        let text = "Text before.\n\n\(row)\n\nText after.\n"
        let written = try await noteAfterTyping(in: text, onLineOf: row, pictures: 5) { frames, bounds in
            CGPoint(x: bounds.maxX - 2, y: frames[4].midY)
        }
        // The phone's row is a grid, whose gaps get a line of their own (`PictureGridCaretHostedTests`).
        let isGrid = SettingsDevice.current == .phone
        XCTAssertEqual(written, "Text before.\n\n\(row)\(isGrid ? "\n\n" : "")typed\n\nText after.\n")
    }

    func testTheBandAtAPicturesEdgesLeavesMostOfItToOpenThePicture() {
        XCTAssertEqual(PictureEdgeTapBand.bandWidth(for: CGSize(width: 360, height: 270)), 12)
        XCTAssertEqual(PictureEdgeTapBand.bandWidth(for: CGSize(width: 50, height: 50)), 6, accuracy: 0.01)
    }

    // MARK: Helpers

    /// Opens the note, taps the block of the line starting with `line` at `point`, types "typed" and gives the note's text.
    private func noteAfterTyping(in text: String = CaretBesidePicturesHostedTests.note, onLineOf line: String, pictures count: Int,
                                 at point: ([CGRect], CGRect) -> CGPoint) async throws -> String {
        var pictures: [String: Data] = [:]
        for (name, color) in [("Red.png", UIColor.systemRed), ("Blue.png", .systemBlue), ("Green.png", .systemGreen)] {
            pictures[name] = Self.pictureData(color: color)
        }
        let note = try await HostedNoteEditor.open(text, pictures: pictures, for: self)
        let editor = note.editor
        let coordinator = try XCTUnwrap(note.coordinator)
        let lineStart = (text as NSString).range(of: line).location
        var context: RenderedBlockMenuContext?
        var frames: [CGRect] = []
        var bounds = CGRect.zero
        try await waitUntil("the pictures of \(line)") {
            editor.layoutIfNeeded()
            let view = editor.subviews.first { view in
                view.interactions.compactMap { interaction in (interaction as? EmbedDragInteraction)?.blockKey }.first
                    .flatMap(coordinator.embedMoving.blockLocation) == lineStart
            }
            context = view.flatMap(RenderedBlockEditSourceMenu.installed(on:))?.context
            frames = context?.drawnPictures?.frames.map(\.frame) ?? []
            bounds = view?.bounds ?? .zero
            return frames.count == count && frames.allSatisfy { frame in frame.width > 20 }
        }
        let placeCaret = try XCTUnwrap(context?.placeCaretBesidePicture, "The line's view takes taps beside its pictures")
        placeCaret(point(frames, bounds))
        XCTAssertTrue(editor.isFirstResponder, "The note is being edited")
        XCTAssertEqual(note.session.text, text, "The tap itself changes nothing in the note.")
        editor.insertText("typed")
        try await waitUntil("the typed text in the note") { note.session.text.contains("typed") }
        return note.session.text
    }

    private static func pictureData(color: UIColor) -> Data? {
        let size = CGSize(width: 400, height: 300)
        return UIGraphicsImageRenderer(size: size).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }.pngData()
    }
}
#endif
