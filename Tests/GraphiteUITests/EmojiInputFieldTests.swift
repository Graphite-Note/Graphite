/**
 * File: EmojiInputFieldTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The Emoji button's field hands over a Genmoji or sticker (an adaptive image glyph) as a picture when it
 *              accepts stickers, and plain emoji as before; on the Mac through the Character Viewer's field editor.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */
import XCTest
import GraphiteTestSupport
import GraphiteApple
@testable import GraphiteUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

@MainActor
final class EmojiInputFieldTests: XCTestCase {
    private func glyph(description: String = "red disc") -> NSAdaptiveImageGlyph {
        NSAdaptiveImageGlyph(imageContent: TestStickerContent.heic(sides: [40, 160], description: description))
    }

    func testAGlyphIsHandedOverAsAStickerWithItsContentAndWords() {
        let glyph = glyph(description: "cat in a hat")
        XCTAssertFalse(glyph.imageContent.isEmpty, "The test glyph must be one the system accepts")
        let text = NSAttributedString(adaptiveImageGlyph: glyph, attributes: [:])
        XCTAssertEqual(EmojiFieldInput.first(in: text, acceptsStickers: true),
                       .sticker(StickerPicture(imageContent: glyph.imageContent, contentDescription: "cat in a hat")))
    }

    func testAFieldForPlainEmojiIgnoresAGlyphAndReadsTheEmoji() {
        let text = NSMutableAttributedString(adaptiveImageGlyph: glyph(), attributes: [:])
        text.append(NSAttributedString(string: "🍋"))
        XCTAssertEqual(EmojiFieldInput.first(in: text, acceptsStickers: false), .emoji("🍋"))
        XCTAssertEqual(EmojiFieldInput.first(in: NSAttributedString(adaptiveImageGlyph: glyph(), attributes: [:]), acceptsStickers: false), nil)
    }

    func testPlainEmojiAndLettersAreReadAsBefore() {
        XCTAssertEqual(EmojiFieldInput.first(in: NSAttributedString(string: "👩🏽‍🚀"), acceptsStickers: true), .emoji("👩🏽‍🚀"))
        XCTAssertNil(EmojiFieldInput.first(in: NSAttributedString(string: "abc"), acceptsStickers: true))
    }

    func testAGlyphWithoutAPictureIsSkipped() {
        // A HEIC without the identifier is refused by the glyph, which then holds no content.
        let emptyGlyph = NSAdaptiveImageGlyph(imageContent: Data())
        let text = NSMutableAttributedString(adaptiveImageGlyph: emptyGlyph, attributes: [:])
        text.append(NSAttributedString(string: "🌵"))
        XCTAssertEqual(EmojiFieldInput.first(in: text, acceptsStickers: true), .emoji("🌵"))
    }

    #if os(macOS)
    /// The Character Viewer inserts a Genmoji through the field editor, which takes it only as rich text.
    func testTheMacFieldEditorTakesAGenmojiAndHandsItOver() async throws {
        var handed: [EmojiFieldInput] = []
        let coordinator = EmojiInputField.Coordinator(hand: { input in handed.append(input) }, acceptsStickers: true)
        let field = CharacterPaletteField()
        field.allowsEditingTextAttributes = true
        field.delegate = coordinator
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        field.frame = NSRect(x: 0, y: 0, width: 120, height: 30)
        window.contentView?.addSubview(field)
        window.showInvisibly()
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertTrue(editor.supportsAdaptiveImageGlyph, "Without rich text the viewer offers no Genmoji")
        let glyph = glyph()
        editor.insert(glyph, replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(handed, [.sticker(StickerPicture(imageContent: glyph.imageContent, contentDescription: "red disc"))])
        let cleared = expectation(description: "The field is cleared for the next choice")
        DispatchQueue.main.async { if field.stringValue.isEmpty { cleared.fulfill() } }
        await fulfillment(of: [cleared], timeout: 2)
    }

    func testAPlainEmojiFieldEditorOffersNoGenmoji() throws {
        let field = CharacterPaletteField()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView?.addSubview(field)
        window.showInvisibly()
        XCTAssertTrue(window.makeFirstResponder(field))
        XCTAssertFalse(try XCTUnwrap(field.currentEditor() as? NSTextView).supportsAdaptiveImageGlyph)
    }
    #endif
}
