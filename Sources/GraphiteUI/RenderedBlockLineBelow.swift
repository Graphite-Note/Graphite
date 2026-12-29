/**
 * File: RenderedBlockLineBelow.swift
 * ----------------------------------
 * Layer: UI
 * Description: Keeps the text under a rendered block in its place on the screen when the block, half scrolled away over
 *              the top, takes another height.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import CoreGraphics
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The first line under a block on the screen, and how far it is below the screen's top.
///
/// A block scrolled past before its view had settled keeps an estimated height until it comes back. Coming back from
/// below, its end shows first, and its real height then moved everything under it, the text being read. TextKit keeps the
/// screen still only for a block that is above it as a whole.
@MainActor
struct RenderedBlockLineBelow {
    private let location: NSTextLocation
    private let distanceBelowTop: CGFloat

    /// Nil unless the block begins above the screen and takes less than half of it: a taller one is what is being read.
    init?(blockIn range: NSRange, of textView: any MarkdownStyledTextView) {
        guard let layout = textView.noteLayout, let contentManager = layout.manager.textContentManager,
              let start = contentManager.location(contentManager.documentRange.location, offsetBy: range.location),
              let end = contentManager.location(start, offsetBy: range.length), end.compare(contentManager.documentRange.endLocation) == .orderedAscending,
              let block = layout.manager.textLayoutFragment(for: start),
              let line = layout.manager.textLayoutFragment(for: end), line.state == .layoutAvailable else { return nil }
        // What is on the screen is laid out, so a block whose first line is not begins above it, wherever TextKit puts that line.
        let beginsAboveTheScreen = block.state != .layoutAvailable || block.layoutFragmentFrame.minY < layout.screen.lowerBound - 1
        let lineTop = line.layoutFragmentFrame.minY
        guard beginsAboveTheScreen, layout.screen.contains(lineTop),
              lineTop - layout.screen.lowerBound < (layout.screen.upperBound - layout.screen.lowerBound) / 2 else { return nil }
        location = line.rangeInElement.location
        distanceBelowTop = lineTop - layout.screen.lowerBound
    }

    /// Scrolls by what the block's new height moved the line.
    func returnToItsPlace(in textView: any MarkdownStyledTextView, blockStart: Int) {
        guard let layout = textView.noteLayout, let contentManager = layout.manager.textContentManager,
              let start = contentManager.location(contentManager.documentRange.location, offsetBy: blockStart),
              let laidOutRange = NSTextRange(location: start, end: location) else { return }
        // On iOS the text view can move the note itself as it lays out again, for a block it had not laid out: by nothing or
        // by the whole change (measured on iOS 27.2). So the line's place is read again after each layout.
        for _ in 0..<Self.attemptCount {
            layout.manager.ensureLayout(for: laidOutRange)
            guard let line = layout.manager.textLayoutFragment(for: location), let screen = textView.noteLayout?.screen else { return }
            let distance = line.layoutFragmentFrame.minY - screen.lowerBound - distanceBelowTop
            // Less than a point is a rounding, not a jump.
            guard abs(distance) >= 1 else { return }
            textView.scrollNote(by: distance)
        }
    }

    private static let attemptCount = 3
}

/// A note's layout and the part of it on the screen, both measured from the top of its text.
struct NoteLayoutOnScreen {
    let manager: NSTextLayoutManager
    let screen: Range<CGFloat>
}

#if canImport(UIKit)
extension UITextView {
    var noteLayout: NoteLayoutOnScreen? {
        guard let textLayoutManager else { return nil }
        let top = contentOffset.y + adjustedContentInset.top - textContainerInset.top
        let height = bounds.height - adjustedContentInset.top - adjustedContentInset.bottom
        return height > 0 ? NoteLayoutOnScreen(manager: textLayoutManager, screen: top..<(top + height)) : nil
    }

    func scrollNote(by distance: CGFloat) {
        let offset = max(-adjustedContentInset.top, contentOffset.y + distance)
        guard isTracking || isDecelerating else {
            contentOffset.y = offset
            layoutIfNeeded()
            return
        }
        // The content offset's setter ends a scroll that is slowing down, so the bounds are moved. TextKit takes the place
        // only from that setter: it moves the bounds back in the next layout (measured on iOS 27.2), which comes here first.
        bounds.origin.y = offset
        layoutIfNeeded()
        if abs(bounds.minY - offset) > 0.5 { bounds.origin.y = offset }
    }
}
#else
extension NSTextView {
    var noteLayout: NoteLayoutOnScreen? {
        guard let textLayoutManager, let clipView = enclosingScrollView?.contentView, clipView.bounds.height > 0 else { return nil }
        let top = clipView.bounds.minY - textContainerOrigin.y
        return NoteLayoutOnScreen(manager: textLayoutManager, screen: top..<(top + clipView.bounds.height))
    }

    func scrollNote(by distance: CGFloat) {
        guard let scrollView = enclosingScrollView else { return }
        let clipView = scrollView.contentView
        let origin = CGPoint(x: clipView.bounds.minX, y: clipView.bounds.minY + distance)
        clipView.scroll(to: clipView.constrainBoundsRect(CGRect(origin: origin, size: clipView.bounds.size)).origin)
        scrollView.reflectScrolledClipView(clipView)
    }
}
#endif

extension MarkdownEditorStyling {
    /// Restyles a block whose height changed, with the text under it staying where it is on the screen. A block being typed
    /// in stays itself: the list opening under a property's field scrolled the field off the top, and the keyboard went.
    func restyleForNewHeight(of entry: LivePreviewBlockEntry, in textView: any MarkdownStyledTextView) {
        let lineBelow = renderedBlocks.hasKeyboard(inViewOf: entry) ? nil : RenderedBlockLineBelow(blockIn: entry.range, of: textView)
        restyle(entry.range, in: textView)
        lineBelow?.returnToItsPlace(in: textView, blockStart: entry.range.location)
    }

    /// Applies heights measured while the text could not be styled.
    func restyleBlocksAwaitingRestyle(in textView: any MarkdownStyledTextView) {
        let keys = renderedBlocks.takeKeysAwaitingRestyle()
        guard !keys.isEmpty else { return }
        for entry in textState.blockEntries where keys.contains(entry.key) { restyleForNewHeight(of: entry, in: textView) }
        didReserveMeasuredHeights(textView)
    }

    /// Restyles the blocks a placement pass found reserving another height than the one now
    /// known for them, on the next turn of the run loop: not inside the layout the pass is
    /// part of.
    func restyleLater(_ entries: [LivePreviewBlockEntry], in textView: any MarkdownStyledTextView) {
        guard !entries.isEmpty, !textState.hasUnstyledEdit else { return }
        let keys = Set(entries.map(\.key))
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView, self.canStyle(textView), !self.textState.hasUnstyledEdit else { return }
            for entry in self.textState.blockEntries where keys.contains(entry.key) { self.restyleForNewHeight(of: entry, in: textView) }
            self.didReserveMeasuredHeights(textView)
        }
    }
}
