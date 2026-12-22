/**
 * File: CoverRepositionKeysTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A cover is repositioned with the Mac's keyboard and with VoiceOver as well as by a drag: how far each moves
 *              the picture, what Return and Escape do, and the note's text getting the keyboard back.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class CoverRepositionKeysTests: XCTestCase {
    func testThePictureMovesWithTheHandAndStopsAtItsEdges() {
        XCTAssertEqual(CoverPosition.position(0.5, movedDownBy: 50, hiddenHeight: 200), 0.25, "Pulled down, it shows more of its top.")
        XCTAssertEqual(CoverPosition.position(0.5, movedDownBy: -50, hiddenHeight: 200), 0.75)
        XCTAssertEqual(CoverPosition.position(0.1, movedDownBy: 50, hiddenHeight: 200), 0)
        XCTAssertEqual(CoverPosition.position(0.9, movedDownBy: -50, hiddenHeight: 200), 1)
        XCTAssertEqual(CoverPosition.position(0.4, movedDownBy: 50, hiddenHeight: 0), 0.4, "Nothing is hidden, so nothing moves.")
    }

    func testVoiceOverMovesThePictureInSteps() {
        XCTAssertEqual(CoverPosition.position(0.5, adjusted: .increment, hiddenHeight: 200), 0.55, accuracy: 0.0001)
        XCTAssertEqual(CoverPosition.position(0.5, adjusted: .decrement, hiddenHeight: 200), 0.45, accuracy: 0.0001)
        XCTAssertEqual(CoverPosition.position(0.98, adjusted: .increment, hiddenHeight: 200), 1)
        XCTAssertEqual(CoverPosition.position(0.02, adjusted: .decrement, hiddenHeight: 200), 0)
        XCTAssertEqual(CoverPosition.position(0.4, adjusted: .increment, hiddenHeight: 0), 0.4)
    }

    #if os(macOS)
    func testTheArrowsMoveTheCoverReturnSavesAndEscapeLeavesItAsItWas() async throws {
        let note = "---\nbanner: \"[[tall.png]]\"\nbanner-y: 50\n---\nHills.\n"
        let root = try TemporaryVault.make(prefix: "CoverKeys", files: ["Trip.md": note], for: self).root
        let pictureLocation = root.appendingPathComponent("tall.png")
        try writeTallPicture(to: pictureLocation)
        let store = VaultStore(root: root)
        let path = try VaultPath("Trip.md")
        let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        session.viewMode = .livePreview

        let saved = SavedPositions()
        let actions = NoteAdditionActions(addEmoji: {}, addCover: { _ in }, removeCover: {}, addDetails: {},
                                          setCoverPosition: { position in saved.positions.append(position) },
                                          findPicture: { _ in .vaultFile(path: .root, location: pictureLocation) })
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        addTeardownBlock { @MainActor in window.close() }
        let scrollView = MarkdownMacTextView.makeScrollableTextView()
        let textView = try XCTUnwrap(scrollView.documentView as? MarkdownMacTextView)
        textView.string = "Hills."
        window.contentView = scrollView
        window.showInvisibly()
        window.layoutIfNeeded()
        let header = NotePageHeaderMacHost.make(session: session, actions: actions, textView: textView)
        textView.pageLookHeader = header
        try await waitUntil("the cover is laid out") { window.layoutIfNeeded(); return header.frame.height > 100 }
        XCTAssertTrue(window.makeFirstResponder(textView))

        try await reposition(header, in: window)
        let hiddenHeight = header.frame.width * 4 - header.frame.height
        try press(NSUpArrowFunctionKey, keyCode: 126, in: window)
        try press(NSUpArrowFunctionKey, keyCode: 126, in: window)
        try press(NSDownArrowFunctionKey, keyCode: 125, modifiers: .shift, in: window)
        try press(Int(UnicodeScalar("x").value), keyCode: 7, in: window)
        try press(NSCarriageReturnCharacter, keyCode: 36, in: window)
        XCTAssertEqual(saved.positions.count, 1)
        // Two steps up and one large step down.
        XCTAssertEqual(try XCTUnwrap(saved.positions.first), 0.5 + (2 * 8 - 40) / hiddenHeight, accuracy: 0.0005)
        XCTAssertEqual(textView.string, "Hills.", "A key without a use for the cover is not typed into the note.")
        try await waitUntil("the text has the keyboard again") { window.firstResponder === textView }

        try await reposition(header, in: window)
        try press(NSUpArrowFunctionKey, keyCode: 126, in: window)
        try press(0x1B, keyCode: 53, in: window)
        try await waitUntil("the text has the keyboard again") { window.firstResponder === textView }
        XCTAssertEqual(saved.positions.count, 1, "Escape saves nothing.")
        XCTAssertEqual(window.unansweredCommands, [])
    }

    /// Chooses Reposition from the cover's own menu, once its picture is loaded, and waits until the cover has the keyboard.
    private func reposition(_ header: NSView, in window: NSWindow) async throws {
        let center = header.convert(CGPoint(x: header.bounds.midX, y: header.bounds.midY), to: nil)
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: center, modifierFlags: [], timestamp: 0,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        try await waitUntil("Reposition is chosen") {
            guard let menu = header.menu(for: event) else { return false }
            menu.update()
            guard let index = menu.items.firstIndex(where: { item in item.title == "Reposition" && item.isEnabled }) else { return false }
            menu.performActionForItem(at: index)
            return true
        }
        try await waitUntil("the cover has the keyboard") { window.firstResponder is CoverRepositionKeyView }
    }

    private func press(_ character: Int, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) throws {
        let characters = String(try XCTUnwrap(UnicodeScalar(character)))
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                                   windowNumber: window.windowNumber, context: nil, characters: characters,
                                                   charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode))
        window.sendEvent(event)
    }

    /// A picture four times as tall as it is wide, most of which a cover hides.
    private func writeTallPicture(to location: URL) throws {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 800, bitsPerSample: 8, samplesPerPixel: 4,
                                                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: location)
    }

    @MainActor private final class SavedPositions {
        var positions: [Double] = []
    }
    #endif
}
