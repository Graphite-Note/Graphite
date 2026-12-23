/**
 * File: EmojiInputButton.swift
 * ----------------------------
 * Layer: UI
 * Description: The Emoji button of the folder popover and the note's Icon… sheet: it opens the system's emoji keyboard
 *              or Character Viewer and hands over the first emoji, Genmoji, sticker or Memoji inserted.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The Emoji button of the folder popover: it shows the chosen emoji, or "Emoji", and opens the
/// system's own emoji picker. On iOS a touch brings up the emoji keyboard; on the Mac a click
/// opens the Character Viewer. The first emoji typed is the one chosen. With `chooseSticker`,
/// the keyboard and the viewer also offer Genmoji, stickers and Memoji, and the first one
/// inserted is handed over as a picture.
struct EmojiInputButton: View {
    let currentEmoji: String?
    var chooseSticker: ((StickerPicture) -> Void)? = nil
    let choose: (String) -> Void
    #if os(macOS)
    /// The field a press from VoiceOver goes to, as a click does.
    @State private var fieldReference = CharacterPaletteFieldReference()
    #endif

    private var field: EmojiInputField {
        #if os(macOS)
        EmojiInputField(acceptsStickers: chooseSticker != nil, fieldReference: fieldReference) { input in hand(input) }
        #else
        EmojiInputField(acceptsStickers: chooseSticker != nil) { input in hand(input) }
        #endif
    }

    var body: some View {
        label
            .bottomButtonLabel()
            .overlay { field }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(currentEmoji.map { emoji in "Emoji, \(emoji)" } ?? "Emoji")
            .accessibilityAddTraits(.isButton)
            #if os(macOS)
            // The field takes clicks alone: a press did nothing.
            .accessibilityAction { fieldReference.field?.openCharacterViewer() }
            #endif
    }

    @ViewBuilder private var label: some View {
        // As Finder's: the chosen emoji takes the symbol's place beside the word.
        if let currentEmoji {
            Label { Text("Emoji") } icon: { Text(currentEmoji) }
        } else {
            Label("Emoji", systemImage: "face.smiling")
        }
    }

    private func hand(_ input: EmojiFieldInput) {
        switch input {
        case .emoji(let emoji): choose(emoji)
        case .sticker(let sticker): chooseSticker?(sticker)
        }
    }
}

/// What the Emoji button's field was given: a plain emoji, or a Genmoji, sticker or Memoji.
enum EmojiFieldInput: Equatable {
    case emoji(String)
    case sticker(StickerPicture)

    /// The first glyph of `text` with a picture, when `acceptsStickers`, else the first emoji of its characters; nil when
    /// the text holds neither (letters typed, or a glyph whose content is empty).
    static func first(in text: NSAttributedString, acceptsStickers: Bool) -> EmojiFieldInput? {
        if acceptsStickers, let sticker = firstSticker(in: text) { return .sticker(sticker) }
        return FolderMark.firstEmoji(in: text.string).map(EmojiFieldInput.emoji)
    }

    private static func firstSticker(in text: NSAttributedString) -> StickerPicture? {
        var sticker: StickerPicture?
        text.enumerateAttribute(.adaptiveImageGlyph, in: NSRange(location: 0, length: text.length)) { value, _, stop in
            guard let glyph = value as? NSAdaptiveImageGlyph, !glyph.imageContent.isEmpty else { return }
            sticker = StickerPicture(imageContent: glyph.imageContent, contentDescription: glyph.contentDescription)
            stop.pointee = true
        }
        return sticker
    }
}

#if canImport(UIKit)
/// A text field the size of the button, drawn as nothing: touching it begins editing with
/// the emoji keyboard, and each emoji typed is handed over and cleared. Accepting stickers, it
/// takes adaptive image glyphs, which brings Genmoji, stickers and Memoji into the keyboard.
struct EmojiInputField: UIViewRepresentable {
    let acceptsStickers: Bool
    let hand: (EmojiFieldInput) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(hand: hand, acceptsStickers: acceptsStickers) }

    func makeUIView(context: Context) -> EmojiKeyboardTextField {
        let field = EmojiKeyboardTextField()
        field.textColor = .clear
        field.tintColor = .clear
        field.autocorrectionType = .no
        field.allowsEditingTextAttributes = acceptsStickers
        field.supportsAdaptiveImageGlyph = acceptsStickers
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: EmojiKeyboardTextField, context: Context) {
        context.coordinator.hand = hand
        context.coordinator.acceptsStickers = acceptsStickers
        field.allowsEditingTextAttributes = acceptsStickers
        field.supportsAdaptiveImageGlyph = acceptsStickers
    }

    @MainActor final class Coordinator: NSObject {
        var hand: (EmojiFieldInput) -> Void
        var acceptsStickers: Bool
        init(hand: @escaping (EmojiFieldInput) -> Void, acceptsStickers: Bool) {
            self.hand = hand
            self.acceptsStickers = acceptsStickers
        }

        @objc func textChanged(_ field: UITextField) {
            let typedText = field.attributedText ?? NSAttributedString()
            field.attributedText = nil
            field.text = ""
            guard let input = EmojiFieldInput.first(in: typedText, acceptsStickers: acceptsStickers) else { return }
            field.resignFirstResponder()
            hand(input)
        }
    }
}

/// Asks for the emoji keyboard, as the system offers no public switch to it: the input mode
/// whose language is "emoji" is the one Messages and Notes bring up.
final class EmojiKeyboardTextField: UITextField {
    override var textInputMode: UITextInputMode? {
        UITextInputMode.activeInputModes.first { inputMode in inputMode.primaryLanguage == "emoji" } ?? super.textInputMode
    }

    override func caretRect(for position: UITextPosition) -> CGRect { .zero }
}
#else
/// A field the size of the button, drawn as nothing: a click makes it the place the
/// Character Viewer types into and opens the viewer; each emoji typed is handed over and cleared.
/// Accepting stickers, its field editor is rich text, which takes adaptive image glyphs, so the
/// viewer offers Genmoji, stickers and Memoji.
struct EmojiInputField: NSViewRepresentable {
    let acceptsStickers: Bool
    var fieldReference: CharacterPaletteFieldReference? = nil
    let hand: (EmojiFieldInput) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(hand: hand, acceptsStickers: acceptsStickers) }

    func makeNSView(context: Context) -> CharacterPaletteField {
        let field = CharacterPaletteField()
        field.allowsEditingTextAttributes = acceptsStickers
        field.delegate = context.coordinator
        fieldReference?.field = field
        return field
    }

    func updateNSView(_ field: CharacterPaletteField, context: Context) {
        context.coordinator.hand = hand
        context.coordinator.acceptsStickers = acceptsStickers
        field.allowsEditingTextAttributes = acceptsStickers
    }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var hand: (EmojiFieldInput) -> Void
        var acceptsStickers: Bool
        init(hand: @escaping (EmojiFieldInput) -> Void, acceptsStickers: Bool) {
            self.hand = hand
            self.acceptsStickers = acceptsStickers
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            // While editing, the field editor holds the glyph; the field's own value may not have it yet.
            let typedText = (field.currentEditor() as? NSTextView)?.textStorage.map { storage in NSAttributedString(attributedString: storage) }
                ?? field.attributedStringValue
            // Cleared once the field editor has finished its change: emptied inside it, the editor's undo grouping
            // for the insertion is left unbalanced and AppKit raises.
            DispatchQueue.main.async { field.stringValue = "" }
            guard let input = EmojiFieldInput.first(in: typedText, acceptsStickers: acceptsStickers) else { return }
            hand(input)
        }
    }
}

/// Where the Emoji button finds its field.
@MainActor final class CharacterPaletteFieldReference {
    weak var field: CharacterPaletteField?
}

final class CharacterPaletteField: NSTextField {
    /// Shows the system's viewer; a test asks for it without showing it.
    var orderFrontViewer: (CharacterPaletteField) -> Void = { field in NSApp.orderFrontCharacterPalette(field) }

    init() {
        super.init(frame: .zero)
        isBordered = false
        drawsBackground = false
        textColor = .clear
        focusRingType = .none
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    override func mouseDown(with event: NSEvent) { openCharacterViewer() }

    /// Makes this field the place the viewer types into, then shows the viewer.
    func openCharacterViewer() {
        window?.makeFirstResponder(self)
        (currentEditor() as? NSTextView)?.insertionPointColor = .clear
        orderFrontViewer(self)
    }
}
#endif
