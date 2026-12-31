/**
 * File: NativeMarkdownEditorMacSessionRequests.swift
 * --------------------------------------------------
 * Layer: UI
 * Description: The Mac's note editor answering its session: the selection, keyboard focus, find bar and jumps it asks for,
 *              and the place in the note it is told.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    // MARK: Session requests

    /// Answers what the session asks of the editor on screen, as the iPad editor does.
    func serveSessionRequests(in textView: NSTextView) {
        goToReadingPlaceIfSwitched(in: textView)
        presentFindIfRequested(in: textView)
        startEditingIfRequested(in: textView)
        selectIfRequested(in: textView)
    }

    /// Moves the cursor where a plugin put it without changing the text; after the update,
    /// as selecting reports back to the session.
    private func selectIfRequested(in textView: NSTextView) {
        guard session.selectionRequest != nil else { return }
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView, let range = self.session.selectionRequest else { return }
            self.session.selectionRequest = nil
            let length = (textView.string as NSString).length
            let selection = CommunityPluginEditorChange.selection(anchor: range.location, head: NSMaxRange(range), inTextOfLength: length)
            textView.setSelectedRange(selection)
            textView.scrollRangeToVisible(selection)
        }
    }

    /// Puts the cursor in a note just created, as Obsidian does, once the editor is in a window.
    func startEditingIfRequested(in textView: NSTextView) {
        guard session.startsEditingWhenShown, textView.window != nil else { return }
        // After the update: becoming first responder during one would re-enter SwiftUI.
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView, let window = textView.window, self.session.startsEditingWhenShown else { return }
            self.session.startsEditingWhenShown = false
            if !PaletteKeyboardReturnView.keepsKeyboard(from: textView) { window.makeFirstResponder(textView) }
        }
    }

    /// After the note switched from reading, shows the line that was at the top of the
    /// reading view: a kept editor would otherwise stay where it was itself.
    func goToReadingPlaceIfSwitched(in textView: NSTextView) {
        guard textView.window != nil, let start = session.takeEditingStart() else { return }
        switch start {
        case .shownText(let snapshot):
            // Where the reading view showed its text, the same text.
            pendingJump = .keepingShownText(snapshot, .paragraphs)
        case .location(let location) where location > 0:
            pendingJump = .topOfCharacter(location)
        case .location:
            // The note's start is the top of the view.
            pendingJump = nil
            topLineHold.release()
            textView.scroll(NSPoint(x: 0, y: 0))
            return
        }
        performPendingJumpIfReady(in: textView)
    }

    /// Opens the find bar the command palette asked for, once the editor is on screen.
    private func presentFindIfRequested(in textView: NSTextView) {
        guard session.findRequest != nil, textView.window != nil else { return }
        // After the update: showing the bar during one would re-enter SwiftUI.
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView, let window = textView.window, let request = self.session.findRequest else { return }
            self.session.findRequest = nil
            window.makeFirstResponder(textView)
            let action: NSTextFinder.Action = switch request {
            case .find: .showFindInterface
            case .findAndReplace: .showReplaceInterface
            case .next: .nextMatch
            case .previous: .previousMatch
            case .useSelection: .setSearchString
            }
            let sender = NSMenuItem()
            sender.tag = action.rawValue
            textView.performTextFinderAction(sender)
        }
    }

    // MARK: Jumps

    /// Makes the pending jump once the view is in a window and has a width.
    func performPendingJumpIfReady(in textView: NSTextView) {
        guard let jump = pendingJump, textView.window != nil, textView.bounds.width > 0 else { return }
        pendingJump = nil
        topLineHold.release()
        let textLength = textView.textStorage?.length ?? 0
        switch jump {
        case .heading(let anchor, let occurrence):
            guard let lineLocation = HeadingLocator.lineLocation(ofHeadingWithAnchor: anchor, occurrence: occurrence, in: currentSource(of: textView)) else { return }
            unfoldSections(hiding: lineLocation, in: textView)
            textView.setSelectedRange(NSRange(location: lineLocation, length: 0))
            scrollToTop(of: lineLocation, in: textView)
        case .textRange(let range):
            guard NSMaxRange(range) <= textLength else { return }
            unfoldSections(hiding: range.location, in: textView)
            // Selecting the match marks it, as a search does on the Mac.
            textView.setSelectedRange(range)
            scrollToTop(of: (currentSource(of: textView)).lineRange(for: NSRange(location: range.location, length: 0)).location, in: textView)
        case .topOfCharacter(let characterLocation):
            scrollToTop(of: min(characterLocation, textLength), in: textView)
        case .keepingShownText(let snapshot, let granularity):
            (textView as? MarkdownMacTextView)?.roomAddedForShownText = 0
            // Another switch, held for its own second, also when it shows the same text as the one before.
            shownTextHold = nil
            keepShownText(snapshot, granularity, in: textView)
        }
    }

    /// How far below the view's top a line brought there starts.
    static let distanceOfTopLine: CGFloat = 12

    /// Brings a character's line to the top of the view, or as near as the note's end allows.
    /// - Parameter distanceBelowTop: How far below the view's top the line's top goes.
    func scrollToTop(of characterLocation: Int, distanceBelowTop: CGFloat = distanceOfTopLine, in textView: NSTextView) {
        guard let textLayoutManager = textView.textLayoutManager, let contentManager = textLayoutManager.textContentManager,
              let location = contentManager.location(contentManager.documentRange.location, offsetBy: characterLocation),
              let precedingRange = NSTextRange(location: contentManager.documentRange.location, end: location) else { return }
        // Positions before the line must be real, not estimated, for the jump to land. The
        // view's height follows the layout only when the viewport is laid out, and a
        // scroll past its current height would stop short.
        textLayoutManager.ensureLayout(for: precedingRange)
        textLayoutManager.textViewportLayoutController.layoutViewport()
        guard let fragment = textLayoutManager.textLayoutFragment(for: location) else { return }
        textView.scroll(NSPoint(x: 0, y: max(0, fragment.layoutFragmentFrame.minY + textView.textContainerOrigin.y - distanceBelowTop)))
    }

    /// Lets the session ask where the editor is, as a tab closes or Graphite leaves the
    /// screen, while the editor shows the note. A pending jump has not landed yet, and is
    /// the place.
    func reportPlace(of textView: NSTextView) {
        session.recordEditorPlace = { [weak self, weak textView] in
            guard let self, let textView, textView.window != nil, self.pendingJump == nil else { return }
            self.recordScrollLocation(of: textView)
        }
        session.editorSwitchSnapshot = { [weak self, weak textView] in
            guard let self, let textView, self.pendingJump == nil else { return nil }
            return self.switchSnapshot(of: textView, .paragraphs)
        }
    }

    /// How far, in points, the clip view's alignment to device pixels can move a scroll position.
    private static let scrollAlignmentAllowance: CGFloat = 1

    /// Remembers the character at the top of the view in the session. While the editor
    /// waits for a new width to settle, that is the line it will return to.
    func recordScrollLocation(of textView: NSTextView) {
        if let heldLocation = topLineHold.heldLocation {
            session.savedScrollLocation = heldLocation
            return
        }
        guard textView.visibleRect.minY > 1 else {
            session.savedScrollLocation = nil
            return
        }
        guard let location = topCharacter(of: textView) else { return }
        session.savedScrollLocation = location
    }

    /// The first character of the line at the top of the view; nil at the note's top,
    /// which needs no return to.
    func topCharacter(of textView: NSTextView) -> Int? {
        topLine(of: textView)?.location
    }

    /// The line at the top of the view, and how far below the view's top its own top is
    /// (negative when it starts above): `scrollToTop` with that distance puts the view back
    /// exactly where it was.
    func topLine(of textView: NSTextView) -> (location: Int, distanceBelowTop: CGFloat)? {
        let visibleTop = textView.visibleRect.minY
        guard visibleTop > 1 else { return nil }
        // `scrollToTop` puts a line `distanceOfTopLine` below the top, but the clip view then aligns its
        // origin to whole device pixels: up to a point earlier on a display of one pixel to the
        // point, which would put the probe in the line above. The allowance keeps it in the line.
        let probeY = visibleTop + Self.distanceOfTopLine + Self.scrollAlignmentAllowance - textView.textContainerOrigin.y
        guard let textLayoutManager = textView.textLayoutManager, let contentManager = textLayoutManager.textContentManager,
              let fragment = textLayoutManager.textLayoutFragment(for: CGPoint(x: 0, y: probeY)) else { return nil }
        let location = contentManager.offset(from: contentManager.documentRange.location, to: fragment.rangeInElement.location)
        return (location, fragment.layoutFragmentFrame.minY + textView.textContainerOrigin.y - visibleTop)
    }
}
#endif
