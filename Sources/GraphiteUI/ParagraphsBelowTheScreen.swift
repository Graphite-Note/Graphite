/**
 * File: ParagraphsBelowTheScreen.swift
 * ------------------------------------
 * Layer: UI
 * Description: Lets TextKit forget the paragraphs far below the screen, which it otherwise moves one by one at each key typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// TextKit keeps every paragraph it has laid out, and gives each one after an edit its new place, twice for a key: once
/// for the letter and once for its styling. In a note read to its end that is most of what a key costs, about 2 µs a
/// paragraph on a Mac. Forgotten, the paragraphs are laid out again as the note is scrolled down to them, as in a note
/// just opened; those on screen, and a few screens below it, stay.
@MainActor
struct ParagraphsBelowTheScreen {
    /// How much text stays laid out below the screen when the rest is forgotten.
    static let keptLength = 8_000
    /// Less than this below the screen is not worth laying out again.
    static let smallestLengthWorthForgetting = 16_000

    /// The end of the text laid out for the screen farthest down the note since the last time any was forgotten.
    private(set) var farthestLaidOutEnd = 0

    /// Told at every layout of the screen's text.
    mutating func viewportWasLaidOut(by textLayoutManager: NSTextLayoutManager?) {
        guard let end = textLayoutManager.flatMap(Self.viewportEnd) else { return }
        farthestLaidOutEnd = max(farthestLaidOutEnd, end)
    }

    /// Forgets the paragraphs far below the screen, if the note was laid out far below it. The text view must not be in the
    /// middle of an edit.
    mutating func forgetIfMany(in textView: any MarkdownStyledTextView) {
        guard let textLayoutManager = textView.textLayoutManager,
              let contentStorage = textLayoutManager.textContentManager as? NSTextContentStorage,
              let viewportEnd = Self.viewportEnd(of: textLayoutManager),
              farthestLaidOutEnd - viewportEnd > Self.smallestLengthWorthForgetting else { return }
        let textStorage = textView.styledTextStorage
        // The cursor may be below the screen, where the text view is about to scroll to.
        let keptEnd = max(viewportEnd, NSMaxRange(textView.styledSelection)) + Self.keptLength
        farthestLaidOutEnd = keptEnd
        guard keptEnd < textStorage.length else { return }
        let start = (textStorage.string as NSString).paragraphRange(for: NSRange(location: keptEnd, length: 0)).location
        let range = NSRange(location: start, length: textStorage.length - start)
        // Told that the attributes there changed, the content storage drops its paragraphs. The text storage itself is not
        // asked, so nothing that follows its edits hears of one.
        contentStorage.processEditing(for: textStorage, edited: .editedAttributes, range: range, changeInLength: 0, invalidatedRange: range)
    }

    private static func viewportEnd(of textLayoutManager: NSTextLayoutManager) -> Int? {
        guard let contentManager = textLayoutManager.textContentManager,
              let viewportRange = textLayoutManager.textViewportLayoutController.viewportRange else { return nil }
        return contentManager.offset(from: contentManager.documentRange.location, to: viewportRange.endLocation)
    }
}
