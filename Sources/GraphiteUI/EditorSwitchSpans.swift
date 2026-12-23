/**
 * File: EditorSwitchSpans.swift
 * -----------------------------
 * Layer: UI
 * Description: Where a note editor draws the note's lines and paragraphs, read from its TextKit layout, for keeping the
 *              text still through a switch of view (NoteViewSwitchPlacement). Shared by the iPad's and the Mac's editor.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import CoreGraphics
import Foundation
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// What an editor keeps on screen for a moment after a switch of view: the rendered blocks it shows measure their
/// height as their views are made, a frame or a few after the switch, and each new height would move the text below
/// the block. Each height the editor reserves meanwhile places the text again, until the person scrolls.
struct EditorShownTextHold {
    /// Longer than a new block view takes to report its settled height.
    static let duration: Duration = .seconds(1)

    let snapshot: NoteViewSwitchSnapshot
    let granularity: EditorSwitchSpans.Granularity
    /// On the editor's clock (`ApplicationClock.now`).
    let deadline: Duration
    /// Where the editor was left scrolled. Another offset is the person's scroll.
    let scrollOffset: CGFloat

    /// How far the scroll offset may move without a scroll: the views align it to device pixels.
    private static let scrollAllowance: CGFloat = 1

    /// A hold of the same text keeps its deadline: placing it again does not extend it.
    static func placed(_ snapshot: NoteViewSwitchSnapshot, _ granularity: EditorSwitchSpans.Granularity, scrollOffset: CGFloat,
                       replacing previous: EditorShownTextHold?, now: Duration) -> EditorShownTextHold {
        let deadline = previous.flatMap { hold in hold.snapshot == snapshot ? hold.deadline : nil } ?? now + duration
        return EditorShownTextHold(snapshot: snapshot, granularity: granularity, deadline: deadline, scrollOffset: scrollOffset)
    }

    /// Whether the text is still held at `currentScrollOffset`: not past the deadline, and not scrolled.
    func holds(at currentScrollOffset: CGFloat, now: Duration) -> Bool {
        now < deadline && abs(currentScrollOffset - scrollOffset) <= Self.scrollAllowance
    }
}

/// The editor's layout as runs of the note (`NoteViewSpan`), measured from the view's top edge.
@MainActor
struct EditorSwitchSpans {
    /// Lines for a switch between Live Preview and Source, which both draw every line. Paragraphs, the lines between two
    /// line breaks, for a switch with the reading view, whose blocks start at a paragraph and which shows no blank line.
    enum Granularity {
        case lines
        case paragraphs
    }

    let textLayoutManager: NSTextLayoutManager
    /// Where the text container's top is in the text view.
    let textTop: CGFloat
    /// The view's top edge in the text view: the line under a bar the text runs under.
    let viewTop: CGFloat
    let visibleHeight: CGFloat

    /// The spans on screen and up to a screen above and below it, as far as the editor has them laid out.
    ///
    /// A paragraph not laid out yet has its place at 0, above everything on screen, so the walk ends at the first one
    /// below the screen. Going on would make TextKit create every paragraph to the note's end: a tenth of a second in a
    /// note of 5,000 lines, and each key typed afterwards three times as slow, since it moves all of them.
    func shownSpans(_ granularity: Granularity) -> [NoteViewSpan] {
        let firstY = viewTop - textTop - visibleHeight
        let lastY = viewTop - textTop + 2 * visibleHeight
        guard let contentManager = textLayoutManager.textContentManager,
              let first = textLayoutManager.textLayoutFragment(for: CGPoint(x: 0, y: max(0, firstY)))?.rangeInElement.location
                ?? Optional(contentManager.documentRange.location) else { return [] }
        let screenEnd = textLayoutManager.textViewportLayoutController.viewportRange?.endLocation
        var spans: [NoteViewSpan] = []
        textLayoutManager.enumerateTextLayoutFragments(from: first, options: []) { fragment in
            guard fragment.state == .layoutAvailable else {
                return screenEnd.map { end in fragment.rangeInElement.location.compare(end) == .orderedAscending } ?? false
            }
            guard fragment.layoutFragmentFrame.minY <= lastY else { return false }
            spans += self.spans(of: fragment, granularity, contentManager: contentManager)
            return true
        }
        return spans
    }

    /// The spans of the paragraphs or lines from the one holding `locations.lowerBound` to the one holding its upper
    /// bound, laid out from the note's start, so their places are real rather than TextKit's estimates.
    /// The view's height follows the layout, which can move the view's top edge when the view gets shorter: an editor
    /// lays the note out to the paragraph at `location` with this first, then reads where its top edge is.
    static func layOut(_ textLayoutManager: NSTextLayoutManager, through location: Int) {
        guard let contentManager = textLayoutManager.textContentManager else { return }
        let documentStart = contentManager.documentRange.location
        let documentLength = contentManager.offset(from: documentStart, to: contentManager.documentRange.endLocation)
        // Through the paragraph that starts there, whole: the note's last one sets how far the view scrolls.
        guard let last = contentManager.location(documentStart, offsetBy: min(location + 1, documentLength)),
              let throughLast = NSTextRange(location: documentStart, end: last) else { return }
        textLayoutManager.ensureLayout(for: throughLast)
        // The view's height follows the layout only when the viewport is laid out. A scroll past its present height
        // would stop short.
        textLayoutManager.textViewportLayoutController.layoutViewport()
    }

    /// The spans of the paragraphs or lines from the one holding `locations.lowerBound` to the one holding its upper
    /// bound, laid out (`layOut(_:through:)` first), so their places are real rather than TextKit's estimates.
    func spans(covering locations: ClosedRange<Int>, _ granularity: Granularity) -> [NoteViewSpan] {
        guard let contentManager = textLayoutManager.textContentManager else { return [] }
        let documentStart = contentManager.documentRange.location
        let documentLength = contentManager.offset(from: documentStart, to: contentManager.documentRange.endLocation)
        guard let first = contentManager.location(documentStart, offsetBy: min(locations.lowerBound, documentLength)),
              let last = contentManager.location(documentStart, offsetBy: min(locations.upperBound, documentLength)) else { return [] }
        guard let firstFragment = textLayoutManager.textLayoutFragment(for: first) else { return [] }
        var spans: [NoteViewSpan] = []
        textLayoutManager.enumerateTextLayoutFragments(from: firstFragment.rangeInElement.location, options: [.ensuresLayout]) { fragment in
            guard fragment.rangeInElement.location.compare(last) != .orderedDescending else { return false }
            spans += self.spans(of: fragment, granularity, contentManager: contentManager)
            return true
        }
        return spans
    }

    /// A line Live Preview hides under a rendered block is a hundredth of a point tall. The block's last one keeps the
    /// block's height as the room below it.
    private static let concealedLineHeight: CGFloat = 1

    private func spans(of fragment: NSTextLayoutFragment, _ granularity: Granularity, contentManager: NSTextContentManager) -> [NoteViewSpan] {
        let fragmentLocation = contentManager.offset(from: contentManager.documentRange.location, to: fragment.rangeInElement.location)
        let fragmentTop = fragment.layoutFragmentFrame.minY + textTop - viewTop
        let lines = fragment.textLineFragments
        let paragraphText = (fragment.textElement as? NSTextParagraph)?.attributedString.string
        // A rendered block is drawn in the room below its hidden source. A line of text ends at its last line.
        let isConcealed = lines.allSatisfy { line in line.typographicBounds.height < Self.concealedLineHeight }
        let isText = !isConcealed && !(paragraphText.map(Self.isCodeFence) ?? false)
        let blockBottom = fragmentTop + fragment.layoutFragmentFrame.height
        switch granularity {
        case .lines:
            return lines.enumerated().map { lineIndex, line in
                let bottom = isConcealed && lineIndex == lines.count - 1 ? blockBottom : fragmentTop + line.typographicBounds.maxY
                return NoteViewSpan(location: fragmentLocation + line.characterRange.location, top: fragmentTop + line.typographicBounds.minY, bottom: bottom,
                                    isText: isText, firstBaseline: isConcealed ? nil : line.glyphOrigin.y)
            }
        case .paragraphs:
            // A blank line is the room between paragraphs, which the reading view draws as spacing.
            guard let firstLine = lines.first, let lastLine = lines.last, let paragraphText,
                  paragraphText.contains(where: { character in !character.isWhitespace }) else { return [] }
            return [NoteViewSpan(location: fragmentLocation, top: fragmentTop + firstLine.typographicBounds.minY,
                                 bottom: isConcealed ? blockBottom : fragmentTop + lastLine.typographicBounds.maxY, isText: isText,
                                 firstBaseline: isConcealed ? nil : firstLine.glyphOrigin.y)]
        }
    }

    /// Whether a paragraph is a code block's opening or closing fence, ``` or ~~~, in a quote or not. It is markup, not
    /// text the person reads: Live Preview draws it a fraction of Source's line (the opening fence 23 points tall with
    /// its baseline at 22, the closing one 9 points), so keeping it still through a switch moved the code and the text
    /// below it by up to 16 points (ViewModeSwitchPlaceMacTests' callout and code, 2026-12-14). The line next to it is kept.
    nonisolated static func isCodeFence(_ paragraphText: String) -> Bool {
        let unquoted = paragraphText.drop { character in character == ">" || character == " " || character == "\t" }
        return unquoted.hasPrefix("```") || unquoted.hasPrefix("~~~")
    }
}
