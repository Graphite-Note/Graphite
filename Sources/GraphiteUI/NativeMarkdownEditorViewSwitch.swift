/**
 * File: NativeMarkdownEditorViewSwitch.swift
 * ------------------------------------------
 * Layer: UI
 * Description: The iPad's and the iPhone's note editor in a switch of view: what it shows as the note leaves it, and
 *              showing the text the reading view or its own other mode showed where it was.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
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
        // TextKit has given the paragraphs it drew other estimated places since: it lays out the screen again.
        if !spans.hasDrawnText(from: textView.contentOffset.y) { spans.textLayoutManager.textViewportLayoutController.layoutViewport() }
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
        // Back from a look at the reading view, whose text the editor still has laid out as it drew it: the view moves a little
        // at most, and nothing above the text is laid out again. A new style, as Source's, lays out everything.
        let isStillDrawn = granularity == .paragraphs && EditorSwitchSpans.draws(textOf: snapshot, in: textLayoutManager)
        if granularity == .paragraphs, !isStillDrawn, shownTextHold?.snapshot != snapshot { forgetLayout(textLayoutManager, in: textView) }
        guard place(snapshot, granularity, locations, textLayoutManager, laysOutFromStart: !isStillDrawn, in: textView) else { return }
        bringOnScreen(snapshot, granularity, locations, textLayoutManager, in: textView)
        textView.setNeedsLayout()
        shownTextHold = .placed(snapshot, granularity, scrollOffset: textView.contentOffset.y, replacing: shownTextHold, now: switchClock.now)
    }

    /// Has TextKit drop every place it knows, and the view start from the note's start. The places of the text passed by are
    /// estimates which another passage cannot be put among: the note came back 40 sections away. TextKit keeps them when only
    /// the layout is invalidated, and drops them for another width.
    private func forgetLayout(_ textLayoutManager: NSTextLayoutManager, in textView: UITextView) {
        let size = textView.textContainer.size
        textView.textContainer.size = CGSize(width: 0, height: size.height)
        textView.textContainer.size = size
        textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: -textView.adjustedContentInset.top), animated: false)
        textLayoutManager.textViewportLayoutController.layoutViewport()
    }

    /// Scrolls to where the paragraphs at `locations` are as `snapshot` shows them. False when the view shows none of them:
    /// it is then at the passage.
    private func place(_ snapshot: NoteViewSwitchSnapshot, _ granularity: EditorSwitchSpans.Granularity, _ locations: ClosedRange<Int>,
                       _ textLayoutManager: NSTextLayoutManager, laysOutFromStart: Bool, in textView: UITextView) -> Bool {
        let topOffset = -textView.adjustedContentInset.top
        // The text view takes the height of the layout at its next layout pass, which an offset past its old height
        // waits for: the text is placed again until it is where it was.
        for _ in 0..<Self.shownTextPlacementPasses {
            // A view the layout makes shorter moves its offset: the offset is read after it.
            if laysOutFromStart { EditorSwitchSpans.layOut(textLayoutManager, through: locations.upperBound) }
            textView.layoutIfNeeded()
            guard let spans = switchSpans(of: textView) else { return false }
            guard let distance = NoteViewSwitchPlacement.scrollDistance(showing: snapshot, incomingSpans: spans.spans(covering: locations, granularity)) else {
                // Nothing shown in common: at least the passage.
                shownTextHold = nil
                if let topLocation = snapshot.topLocation { scrollToTop(of: topLocation, in: textView) }
                return false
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
        return true
    }

    /// Has TextKit go to the passage itself when the text drawn after the placing is another one. TextKit keeps the layout
    /// of the text around the screen and estimates the rest, so in a very long note a place laid out from the note's start
    /// is another one once the view is there: the note came back from reading up to 220 sections away.
    private func bringOnScreen(_ snapshot: NoteViewSwitchSnapshot, _ granularity: EditorSwitchSpans.Granularity, _ locations: ClosedRange<Int>,
                               _ textLayoutManager: NSTextLayoutManager, in textView: UITextView) {
        textView.layoutIfNeeded()
        // Any of the text read, not the first paragraph: one the top edge cuts can be left out of the text drawn, and going to it
        // took away a note that was in its place.
        guard let topLocation = snapshot.topLocation, !EditorSwitchSpans.draws(textOf: snapshot, in: textLayoutManager),
              let contentManager = textLayoutManager.textContentManager,
              let textLocation = contentManager.location(contentManager.documentRange.location, offsetBy: topLocation) else { return }
        let viewportController = textLayoutManager.textViewportLayoutController
        for _ in 0..<Self.maximumTopLinePlacements {
            let isOnScreen = EditorSwitchSpans.isOnScreen(topLocation, in: textLayoutManager) == true
            // Not again once it is drawn: the paragraph's place is given from where the view is scrolled, so each time is another.
            if !isOnScreen { viewportController.relocateViewport(to: textLocation) }
            guard let spans = switchSpans(of: textView)?.spans(covering: locations, granularity),
                  let distance = NoteViewSwitchPlacement.scrollDistance(showing: snapshot, incomingSpans: spans) else { return }
            if isOnScreen, abs(distance) < 0.5 { return }
            textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: max(-textView.adjustedContentInset.top, textView.contentOffset.y + distance)),
                                      animated: false)
            viewportController.layoutViewport()
        }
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
