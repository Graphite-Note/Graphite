/**
 * File: NativeMarkdownEditorViewSwitch.swift
 * ------------------------------------------
 * Layer: UI
 * Description: The iPad's and the iPhone's note editor in a switch of view: what it shows as the note leaves it, and
 *              showing the text the reading view or its own other mode showed where it was.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    /// The editor's lines or paragraphs on and around the screen, from the top edge the person sees: below the bar the
    /// phone's text runs under.
    func switchSpans(of textView: UITextView) -> EditorSwitchSpans? {
        guard let textLayoutManager = textView.textLayoutManager else { return nil }
        let insets = textView.adjustedContentInset
        return EditorSwitchSpans(textLayoutManager: textLayoutManager, textTop: textView.textContainerInset.top,
                                 viewTop: textView.contentOffset.y + insets.top, visibleHeight: textView.bounds.height - insets.top - insets.bottom)
    }

    /// What the editor shows now, for the view the note switches to, nil out of a window.
    func switchSnapshot(of textView: UITextView, _ granularity: EditorSwitchSpans.Granularity) -> NoteViewSwitchSnapshot? {
        guard textView.window != nil, textView.bounds.width > 0, let spans = switchSpans(of: textView) else { return nil }
        let isAtTop = textView.contentOffset.y <= -textView.adjustedContentInset.top + 1
        return NoteViewSwitchSnapshot(spans: spans.shownSpans(granularity), visibleHeight: spans.visibleHeight, isAtTop: isAtTop)
    }

    /// Scrolls so the text `snapshot` showed is where it showed it, and holds it there while the rendered blocks it
    /// shows measure their height.
    func keepShownText(_ snapshot: NoteViewSwitchSnapshot, _ granularity: EditorSwitchSpans.Granularity, in textView: UITextView) {
        let topOffset = -textView.adjustedContentInset.top
        topLineSinceWidthChange = nil
        guard !snapshot.isAtTop else {
            shownTextHold = nil
            textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: topOffset), animated: false)
            return
        }
        guard let locations = snapshot.locationRange, let textLayoutManager = textView.textLayoutManager else { return }
        // The text view takes the height of the layout at its next layout pass, which an offset past its old height
        // waits for: the text is placed again until it is where it was.
        for _ in 0..<Self.shownTextPlacementPasses {
            // A view the layout makes shorter moves its offset: the offset is read after it.
            EditorSwitchSpans.layOut(textLayoutManager, through: locations.upperBound)
            textView.layoutIfNeeded()
            guard let spans = switchSpans(of: textView) else { return }
            guard let distance = NoteViewSwitchPlacement.scrollDistance(showing: snapshot, incomingSpans: spans.spans(covering: locations, granularity)) else {
                // Nothing shown in common: at least the passage.
                shownTextHold = nil
                if let topLocation = snapshot.topLocation { scrollToTop(of: topLocation, in: textView) }
                return
            }
            guard abs(distance) >= 0.5 else { break }
            var maximumOffset = maximumContentOffset(of: textView, layoutManager: textLayoutManager)
            let wantedOffset = textView.contentOffset.y + distance
            // The other view showed the note's end higher than this one scrolls: room is added below the last line.
            if wantedOffset > maximumOffset + 0.5, let markdownTextView = textView as? MarkdownTextView {
                markdownTextView.roomAddedForShownText += wantedOffset - maximumOffset
                markdownTextView.layoutIfNeeded()
                maximumOffset = maximumContentOffset(of: textView, layoutManager: textLayoutManager)
            }
            textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: min(max(topOffset, textView.contentOffset.y + distance), maximumOffset)),
                                      animated: false)
        }
        textView.setNeedsLayout()
        shownTextHold = .placed(snapshot, granularity, scrollOffset: textView.contentOffset.y, replacing: shownTextHold, now: switchClock.now)
    }

    /// Tells a switch of view that waits for the editor that its text is where it starts.
    func tellNoteTextIsPlaced(in textView: UITextView) {
        guard textView.window != nil, textView.bounds.width > 0, pendingJump == nil else { return }
        session.viewArrival.textIsPlaced(inReadingView: false)
    }

    /// How many times the text is placed before the view's height has followed its layout.
    private static let shownTextPlacementPasses = 3

    /// The pane set the bars' insets after the switch, and UIKit moved the offset into the view's old content size: the
    /// held text is placed again.
    func keepHeldShownTextAfterInsetChange(in textView: UITextView) {
        guard let hold = shownTextHold, switchClock.now < hold.deadline, pendingJump == nil, !textView.isDragging, !textView.isDecelerating else { return }
        keepShownText(hold.snapshot, hold.granularity, in: textView)
    }

    /// Places the held text again after a block's new height moved it, unless the person has scrolled since.
    func keepHeldShownText(in textView: UITextView) {
        guard let hold = shownTextHold else { return }
        guard hold.holds(at: textView.contentOffset.y, now: switchClock.now), pendingJump == nil, !textView.isDragging, !textView.isDecelerating else {
            shownTextHold = nil
            return
        }
        keepShownText(hold.snapshot, hold.granularity, in: textView)
    }
}
#endif
