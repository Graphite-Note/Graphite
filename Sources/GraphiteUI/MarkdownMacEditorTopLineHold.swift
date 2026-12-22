/**
 * File: MarkdownMacEditorTopLineHold.swift
 * ----------------------------------------
 * Layer: UI
 * Description: Keeps the Mac note editor at the line at its top through a change of width.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

/// The line a Mac note editor showed at its top when its width began to change, or when it left
/// the window: opening a split, or hiding its tab, takes it out and gives it a new width before
/// it returns. A new width makes TextKit replace its layout with estimates while the scroll
/// offset stays the same number, so another passage would be at the top. Going back lays out
/// everything before the line (12 ms in a 40 KB note, 125 ms in 400 KB), so of a run of widths
/// only the first goes back at once, as when a split opens, and the line is found again when
/// the width has settled.
@MainActor
final class MarkdownMacEditorTopLineHold {
    /// Longer than the sidebar's animation, which changes the width many times. The iPad's editor waits as long.
    private static let settlingTime: Duration = .milliseconds(350)

    struct TopLine {
        let location: Int
        /// How far below the view's top the line's top is; negative when it starts above.
        let distanceBelowTop: CGFloat
        let textLength: Int
        /// The scroll offset when the line was last put in its place, which a new width leaves as it was.
        fileprivate(set) var scrollOffset: CGFloat?
        /// The width of the text when the line was held.
        let columnWidth: CGFloat
        /// The line went back to its place at the first width of the run; the later ones wait.
        fileprivate(set) var wentBackAtOnce = false
    }

    private let clock: any ApplicationClock
    private(set) var topLine: TopLine?
    private var settling: Task<Void, Never>?

    init(clock: any ApplicationClock) {
        self.clock = clock
    }

    /// Where the editor is while it waits: the view shows another passage until then.
    var heldLocation: Int? { topLine?.location }

    /// Only the first of a run of changes says what the line was: the later ones see estimates.
    func hold(_ line: (location: Int, distanceBelowTop: CGFloat)?, textLength: Int, scrollOffset: CGFloat?, columnWidth: CGFloat) {
        guard topLine == nil, let line else { return }
        topLine = TopLine(location: line.location, distanceBelowTop: line.distanceBelowTop, textLength: textLength, scrollOffset: scrollOffset,
                          columnWidth: columnWidth)
    }

    /// The line is in its place at the first width of the run, and stays held for the widths that may follow.
    func wentBackAtOnce(scrollOffset: CGFloat) {
        topLine?.wentBackAtOnce = true
        topLine?.scrollOffset = scrollOffset
    }

    /// The editor left the window: the line stays held for when it returns, with nothing to wait for until then.
    func stopWaiting() {
        settling?.cancel()
        settling = nil
    }

    /// AppKit scrolled the view as its size changed: a note too short in its new width for the offset it had shows its end.
    func followScroll(by distance: CGFloat) {
        if let heldOffset = topLine?.scrollOffset { topLine?.scrollOffset = heldOffset + distance }
    }

    /// Calls `returnToLine` once the width has stopped changing. Text edited in the meantime
    /// moved the line, and the edit has shown its own place. A scroll in the meantime chose
    /// another place: a new width leaves the scroll offset as it was, so an offset that moved
    /// since the line was held was moved by the scroll bar, the keyboard, or a trackpad
    /// gesture whose later events AppKit's responsive scrolling handles without the text view
    /// (only a gesture's first event reaches `scrollWheel(with:)`, which releases the line).
    func returnWhenSettled(currentTextLength: @escaping () -> Int?, currentScrollOffset: @escaping () -> CGFloat?,
                           returnToLine: @escaping (TopLine) -> Void) {
        guard let topLine else { return }
        guard !hasScrolled(since: topLine, currentScrollOffset: currentScrollOffset()) else { return release() }
        settling?.cancel()
        settling = Task { @MainActor [weak self, clock] in
            guard (try? await clock.sleep(for: Self.settlingTime)) != nil, // Fails only when cancelled: by a later width, or `release`.
                  let self, let topLine = self.topLine else { return }
            self.release()
            guard currentTextLength() == topLine.textLength, !self.hasScrolled(since: topLine, currentScrollOffset: currentScrollOffset()) else { return }
            returnToLine(topLine)
        }
    }

    /// How far the scroll offset may move without a scroll: the clip view aligns it to device pixels.
    private static let scrollAllowance: CGFloat = 1

    private func hasScrolled(since topLine: TopLine, currentScrollOffset: CGFloat?) -> Bool {
        guard let heldOffset = topLine.scrollOffset, let currentScrollOffset else { return false }
        return abs(currentScrollOffset - heldOffset) > Self.scrollAllowance
    }

    /// The person or a jump has chosen another place, or the editor left the screen.
    func release() {
        stopWaiting()
        topLine = nil
    }
}

extension MarkdownMacTextView {
    /// Does `endOfResize` with the view staying where it is while its top is above the note's text, at the cover, the icon
    /// or the title. As a live resize ends (the window's edge let go, or a sidebar or the inspector done opening or
    /// closing), AppKit scrolls to the text it had at the top, and it knows nothing of what Graphite draws above the text:
    /// a note at its very top lost its title (HUNT-447).
    func keepPageHeaderShown(during endOfResize: () -> Void) {
        guard let scrollView = enclosingScrollView, scrollView.contentView.bounds.minY < textContainerOrigin.y else { return endOfResize() }
        let clipView = scrollView.contentView
        let shownOrigin = clipView.bounds.origin
        endOfResize()
        // AppKit repeats its scroll as the text is next laid out, so that layout is done before the view goes back.
        textLayoutManager?.textViewportLayoutController.layoutViewport()
        guard clipView.bounds.minY != shownOrigin.y else { return }
        clipView.scroll(to: clipView.constrainBoundsRect(NSRect(origin: shownOrigin, size: clipView.bounds.size)).origin)
        scrollView.reflectScrolledClipView(clipView)
    }
}

extension NativeMarkdownEditor.Coordinator {
    /// Follows the text view's changes of width, its leaving the window and the person's scrolling.
    func holdTopLineThroughWidthChanges(of textView: MarkdownMacTextView) {
        textView.willLeaveWindow = { [weak self, weak textView] in
            guard let self, let textView else { return }
            self.holdTopLine(of: textView)
            self.topLineHold.stopWaiting()
        }
        textView.willChangeWidth = { [weak self, weak textView] in
            guard let self, let textView else { return }
            self.holdTopLine(of: textView)
        }
        textView.didChangeWidth = { [weak self, weak textView] in
            guard let self, let textView else { return }
            self.returnToTopLineOnceSettled(in: textView)
        }
        textView.didLayOutAtNewWidth = { [weak self, weak textView] in
            guard let self, let textView else { return }
            self.returnToTopLineAtFirstWidth(in: textView)
        }
        textView.didScrollItself = { [weak self] distance in self?.topLineHold.followScroll(by: distance) }
        textView.didScrollByWheel = { [weak self] in self?.topLineHold.release() }
    }

    private func holdTopLine(of textView: NSTextView) {
        guard textView.window != nil, textView.bounds.width > 0, pendingJump == nil else { return }
        topLineHold.hold(topLine(of: textView), textLength: textView.textStorage?.length ?? 0, scrollOffset: textView.visibleRect.minY,
                         columnWidth: textView.renderedBlockColumnWidth)
    }

    /// A split that opens or closes gives the editor its new width in one step: the line goes back before the view is
    /// drawn, which showed another passage for 0.4 seconds first. In a live resize every step is a new width, and the line
    /// waits for the last one.
    private func returnToTopLineAtFirstWidth(in textView: NSTextView) {
        guard !textView.inLiveResize, let line = topLineHold.topLine, !line.wentBackAtOnce, line.textLength == textView.textStorage?.length,
              line.columnWidth != textView.renderedBlockColumnWidth else { return }
        returnToTopLine(line, in: textView)
        topLineHold.wentBackAtOnce(scrollOffset: textView.visibleRect.minY)
    }

    /// In the window, as a change of width out of it says nothing yet about where the lines will be.
    func returnToTopLineOnceSettled(in textView: NSTextView) {
        guard textView.window != nil else { return }
        topLineHold.returnWhenSettled(currentTextLength: { [weak textView] in textView?.textStorage?.length },
                                      currentScrollOffset: { [weak textView] in textView?.visibleRect.minY }) { [weak self, weak textView] line in
            guard let self, let textView else { return }
            self.returnToTopLine(line, in: textView)
        }
    }

    private func returnToTopLine(_ line: MarkdownMacEditorTopLineHold.TopLine, in textView: NSTextView) {
        // The layout has a cost, and a width that left the text's column as it was moved nothing. In a new column the line
        // can still be found at the top with the lines above it not laid out yet: they were a second later, and the view
        // showed a passage several sections on.
        guard textView.window != nil, pendingJump == nil,
              topCharacter(of: textView) != line.location || line.columnWidth != textView.renderedBlockColumnWidth else { return }
        putInPlace(line, in: textView)
    }

    private func discardLayout(before characterLocation: Int, in textView: NSTextView) {
        guard let textLayoutManager = textView.textLayoutManager, let contentManager = textLayoutManager.textContentManager,
              let end = contentManager.location(contentManager.documentRange.location, offsetBy: characterLocation),
              let range = NSTextRange(location: contentManager.documentRange.location, end: end) else { return }
        textLayoutManager.invalidateLayout(for: range)
    }

    /// Puts the line as far from the view's top as it was, or at the top when it is too short for that in the new column.
    private func putInPlace(_ line: MarkdownMacEditorTopLineHold.TopLine, in textView: NSTextView) {
        scrollToTop(of: line.location, distanceBelowTop: line.distanceBelowTop, in: textView)
        guard topCharacter(of: textView) != line.location else { return }
        // TextKit can still have the lines above at their heights in the old column, and takes them for laid out.
        discardLayout(before: line.location, in: textView)
        scrollToTop(of: line.location, distanceBelowTop: line.distanceBelowTop, in: textView)
        if topCharacter(of: textView) != line.location { scrollToTop(of: line.location, in: textView) }
    }
}
#endif
