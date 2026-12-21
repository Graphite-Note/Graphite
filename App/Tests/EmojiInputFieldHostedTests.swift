/**
 * File: EmojiInputFieldHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The Emoji button's hidden field on iOS takes a Genmoji or sticker as the emoji keyboard inserts it (an
 *              adaptive image glyph) and hands it over as a picture, and stays plain where stickers are not taken.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */
#if os(iOS)
import XCTest
import UIKit
import ImageIO
import UniformTypeIdentifiers
import GraphiteApple
@testable import GraphiteUI

@MainActor
final class EmojiInputFieldHostedTests: XCTestCase {
    /// A Genmoji made for the test: a HEIC with the identifier in the TIFF DocumentName field, which
    /// `NSAdaptiveImageGlyph(imageContent:)` needs (as `TestStickerContent`, which this target does not build).
    private func glyph() throws -> NSAdaptiveImageGlyph {
        let encoded = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(encoded, UTType.heic.identifier as CFString, 2, nil))
        let properties: [CFString: Any] = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDocumentName: "hosted-test-sticker",
                                                                           kCGImagePropertyTIFFImageDescription: "red disc"]]
        for side in [40, 160] {
            let context = try XCTUnwrap(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            context.fillEllipse(in: CGRect(x: 0, y: 0, width: side, height: side))
            CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), properties as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let glyph = NSAdaptiveImageGlyph(imageContent: encoded as Data)
        XCTAssertFalse(glyph.imageContent.isEmpty, "The test glyph must be one the system accepts")
        return glyph
    }

    private func fieldInWindow(acceptsStickers: Bool, hand: @escaping (EmojiFieldInput) -> Void) throws -> (EmojiKeyboardTextField, UIWindow, EmojiInputField.Coordinator) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 200, height: 80)
        let coordinator = EmojiInputField.Coordinator(hand: hand, acceptsStickers: acceptsStickers)
        let field = EmojiKeyboardTextField(frame: CGRect(x: 0, y: 0, width: 120, height: 36))
        field.allowsEditingTextAttributes = acceptsStickers
        field.supportsAdaptiveImageGlyph = acceptsStickers
        field.addTarget(coordinator, action: #selector(EmojiInputField.Coordinator.textChanged(_:)), for: .editingChanged)
        window.addSubview(field)
        window.isHidden = false
        return (field, window, coordinator)
    }

    func testAGenmojiInsertedIntoTheFieldIsHandedOverAsAPicture() throws {
        var handed: [EmojiFieldInput] = []
        let (field, window, coordinator) = try fieldInWindow(acceptsStickers: true) { input in handed.append(input) }
        defer { window.isHidden = true; _ = coordinator }
        XCTAssertTrue(field.becomeFirstResponder())
        let glyph = try glyph()
        // The keyboard inserts a Genmoji through UITextInput's optional method, which a field taking glyphs answers.
        XCTAssertTrue(field.responds(to: NSSelectorFromString("insertAdaptiveImageGlyph:replacementRange:")))
        field.insert(glyph, replacementRange: try XCTUnwrap(field.selectedTextRange))
        // Inserting through UITextInput may not send editingChanged as the keyboard does; send it as the keyboard would.
        if handed.isEmpty { field.sendActions(for: .editingChanged) }
        XCTAssertEqual(handed, [.sticker(StickerPicture(imageContent: glyph.imageContent, contentDescription: "red disc"))])
        XCTAssertEqual(field.text ?? "", "", "The field is cleared for the next choice")
    }

    func testAnEmojiTypedIntoTheFieldIsHandedOverAsText() throws {
        var handed: [EmojiFieldInput] = []
        let (field, window, coordinator) = try fieldInWindow(acceptsStickers: true) { input in handed.append(input) }
        defer { window.isHidden = true; _ = coordinator }
        XCTAssertTrue(field.becomeFirstResponder())
        field.insertText("🍋")
        if handed.isEmpty { field.sendActions(for: .editingChanged) }
        XCTAssertEqual(handed, [.emoji("🍋")])
    }
}
#endif
