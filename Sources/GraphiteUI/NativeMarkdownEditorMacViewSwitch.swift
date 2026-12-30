/**
 * File: NativeMarkdownEditorMacViewSwitch.swift
 * ---------------------------------------------
 * Layer: UI
 * Description: The Mac note editor's part in a switch of view: what it shows as the note leaves it, and showing the
 *              text the reading view or its own other mode showed where it was.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    /// The editor's lines or paragraphs on and around the screen, from the top edge the person sees: below the
    /// window's bar, which the text scrolls under.
    func switchSpans(of textView: NSTextView) -> EditorSwitchSpans? {
        guard let textLayoutManager = textView.textLayoutManager, let scrollView = textView.enclosingScrollView else { return nil }
        let clipBounds = scrollView.contentView.bounds
        let coveredTop = Self.coveredTop(of: scrollView)
        return EditorSwitchSpans(textLayoutManager: textLayoutManager, textTop: textView.textContainerOrigin.y,
                                 viewTop: clipBounds.minY + coveredTop, visibleHeight: clipBounds.height - coveredTop)
    }

    /// How much of the editor's top the window's bar covers. The editor's text scrolls under the bar with no inset,
    /// where the reading view's scroll view takes the bar's height as its inset: both views measure from the bar's
    /// bottom, which the person sees as the top.
    static func coveredTop(of scrollView: NSScrollView) -> CGFloat {
        guard let window = scrollView.window else { return scrollView.contentInsets.top }
        let frameInWindow = scrollView.convert(scrollView.bounds, to: nil)
        return max(scrollView.contentInsets.top, frameInWindow.maxY - window.contentLayoutRect.maxY)
    }

    /// What the editor shows now, for the view the note switches to, nil out of a window.
    func switchSnapshot(of textView: NSTextView, _ granularity: EditorSwitchSpans.Granularity) -> NoteViewSwitchSnapshot? {
        guard textView.window != nil, textView.bounds.width > 0, let spans = switchSpans(of: textView),
              let scrollView = textView.enclosingScrollView else { return nil }
        let isAtTop = scrollView.contentView.bounds.minY <= -scrollView.contentInsets.top + 1
        return NoteViewSwitchSnapshot(spans: spans.shownSpans(granularity), visibleHeight: spans.visibleHeight, isAtTop: isAtTop)
    }

    /// Scrolls so the text `snapshot` showed is where it showed it, and holds it there while the rendered blocks it
    /// shows measure their height.
    func keepShownText(_ snapshot: NoteViewSwitchSnapshot, _ granularity: EditorSwitchSpans.Granularity, in textView: NSTextView) {
        guard let scrollView = textView.enclosingScrollView, let textLayoutManager = textView.textLayoutManager else { return }
        let clipView = scrollView.contentView
        guard !snapshot.isAtTop else {
            shownTextHold = nil
            clipView.scroll(to: NSPoint(x: clipView.bounds.minX, y: -scrollView.contentInsets.top))
            scrollView.reflectScrolledClipView(clipView)
            return
        }
        guard let locations = snapshot.locationRange else { return }
        // A view the layout makes shorter moves its top edge: the edge is read after it.
        EditorSwitchSpans.layOut(textLayoutManager, through: locations.upperBound)
        guard let spans = switchSpans(of: textView) else { return }
        guard let distance = NoteViewSwitchPlacement.scrollDistance(showing: snapshot, incomingSpans: spans.spans(covering: locations, granularity)) else {
            // Nothing shown in common: at least the passage.
            shownTextHold = nil
            if let topLocation = snapshot.topLocation { scrollToTop(of: topLocation, in: textView) }
            return
        }
        // The other view showed the note's end higher than this one scrolls: room is added below the last line, as much as is
        // missing once a block the note ends with has the height it measured.
        if let markdownTextView = textView as? MarkdownMacTextView {
            markdownTextView.updateRoomBelowTextForVisibleHeight()
            let maximumOffset = textView.frame.maxY - clipView.bounds.height
            let roomNeeded = max(0, markdownTextView.roomAddedForShownText + clipView.bounds.minY + distance - maximumOffset)
            if abs(roomNeeded - markdownTextView.roomAddedForShownText) > 0.5 { markdownTextView.roomAddedForShownText = roomNeeded }
        }
        let destination = clipView.constrainBoundsRect(NSRect(origin: NSPoint(x: clipView.bounds.minX, y: clipView.bounds.minY + distance),
                                                             size: clipView.bounds.size)).origin
        clipView.scroll(to: destination)
        scrollView.reflectScrolledClipView(clipView)
        shownTextHold = .placed(snapshot, granularity, scrollOffset: clipView.bounds.minY, replacing: shownTextHold, now: switchClock.now)
    }

    /// Tells a switch of view that waits for the editor that its text is where it starts.
    func tellNoteTextIsPlaced(in textView: NSTextView) {
        guard textView.window != nil, textView.bounds.width > 0, pendingJump == nil else { return }
        session.viewArrival.textIsPlaced(inReadingView: false)
    }

    /// Places the held text again after a block's new height moved it, unless the person has scrolled since.
    func keepHeldShownText(in textView: NSTextView) {
        guard let hold = shownTextHold else { return }
        guard let clipView = textView.enclosingScrollView?.contentView, hold.holds(at: clipView.bounds.minY, now: switchClock.now), pendingJump == nil else {
            shownTextHold = nil
            return
        }
        keepShownText(hold.snapshot, hold.granularity, in: textView)
    }
}
#endif
