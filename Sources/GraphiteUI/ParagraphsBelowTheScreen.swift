/**
 * File: ParagraphsBelowTheScreen.swift
 * ------------------------------------
 * Layer: UI
 * Description: Lets TextKit forget the paragraphs far below the screen, which it otherwise moves one by one at each key typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 26/12/2026
 */

import Synchronization
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// TextKit keeps every paragraph it has made, and gives each one after an edit its new place, twice for a key: once
/// for the letter and once for its styling. In a note read to its end that is most of what a key costs, about 2 µs a
/// paragraph on a Mac. Forgotten, the paragraphs are made again as the note is scrolled down to them, as in a note
/// just opened; those on screen, and a few screens below it, stay.
///
/// The paragraphs TextKit holds are counted as they are made and let go, on screen or not. The end of the screen's text
/// alone says too little: after a new theme, TextKit looked for the screen's text through the whole note, and each key moved
/// 2,500 paragraphs below it.
final class ParagraphsBelowTheScreen: Sendable {
    /// How much text stays laid out below the screen when the rest is forgotten.
    static let keptLength = 8_000
    /// Nothing is forgotten before TextKit holds this many more paragraphs than it did at least: it makes the screen's and
    /// the note's last hundred again at nearly every key.
    static let fewestWorthForgetting = 500
    /// Nor before the screen is this much text higher in the note than where nothing was left below it.
    static let shortestWayUp = 16_000

    private struct Held {
        var count = 0
        /// The fewest held since the last time any were forgotten.
        var fewest = 0
        /// From where in the note on the last ones were forgotten.
        var forgottenFrom = 0
    }

    private let held = Mutex(Held())

    /// Told of each paragraph as TextKit makes it, which it may do on any thread.
    func paragraphWasMade() {
        held.withLock { held in held.count += 1 }
    }

    /// Told of each one TextKit lets go.
    func paragraphWasLetGo() {
        held.withLock { held in
            held.count -= 1
            held.fewest = min(held.fewest, held.count)
        }
    }

    /// Forgets the paragraphs far below the screen, if TextKit may hold many there. The text view must not be in the middle of
    /// an edit.
    @MainActor
    func forgetIfMany(in textView: any MarkdownStyledTextView) {
        guard held.withLock({ held in held.count > Self.fewestWorthForgetting }),
              let layout = textView.noteLayout, let contentStorage = layout.manager.textContentManager as? NSTextContentStorage,
              let viewportEnd = Self.viewportEnd(of: layout) else { return }
        // The cursor may be below the screen, where the text view is about to scroll to.
        let keptEnd = max(viewportEnd, NSMaxRange(textView.styledSelection)) + Self.keptLength
        let mayHoldMany = held.withLock { held in
            guard held.count - held.fewest > Self.fewestWorthForgetting || held.forgottenFrom - keptEnd > Self.shortestWayUp else { return false }
            held.fewest = held.count
            held.forgottenFrom = keptEnd
            return true
        }
        let textStorage = textView.styledTextStorage
        guard mayHoldMany, keptEnd < textStorage.length else { return }
        let start = (textStorage.string as NSString).paragraphRange(for: NSRange(location: keptEnd, length: 0)).location
        let range = NSRange(location: start, length: textStorage.length - start)
        // Told that the attributes there changed, the content storage drops its paragraphs. The text storage itself is not
        // asked, so nothing that follows its edits hears of one.
        contentStorage.processEditing(for: textStorage, edited: .editedAttributes, range: range, changeInLength: 0, invalidatedRange: range)
    }

    /// Where the text TextKit laid out for the screen ends; nil while the note is scrolled elsewhere and that is still to be
    /// laid out: the text on screen would be forgotten, as an editor leaving the window did, which came back to another line.
    @MainActor
    private static func viewportEnd(of layout: NoteLayoutOnScreen) -> Int? {
        let viewport = layout.manager.textViewportLayoutController
        guard let contentManager = layout.manager.textContentManager, let viewportRange = viewport.viewportRange,
              viewport.viewportBounds.minY < layout.screen.upperBound, viewport.viewportBounds.maxY > layout.screen.lowerBound else { return nil }
        return contentManager.offset(from: contentManager.documentRange.location, to: viewportRange.endLocation)
    }
}
