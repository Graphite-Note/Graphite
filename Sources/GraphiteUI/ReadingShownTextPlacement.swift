/**
 * File: ReadingShownTextPlacement.swift
 * -------------------------------------
 * Layer: UI
 * Description: The reading view showing the text the editor showed where the editor showed it, after a switch from
 *              Live Preview or Source, as its lazy stack lays the blocks out.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 14/12/2026
 */

import GraphiteCore
import SwiftUI

/// Places the reading view by `NoteViewSwitchPlacement`: the block the editor had at its top is brought into the lazy
/// stack, then the view is moved by what the blocks and their paragraphs say, again as the stack replaces its
/// estimates, until it no longer moves. A scroll by hand meanwhile wins.
@MainActor
struct ReadingShownTextPlacement {
    let position: ReadingPosition
    let clock: any ApplicationClock

    /// How many times the view corrects its place while the lazy stack lays out the blocks around it.
    static let attemptLimit = 12
    /// How long the stack lays out between two corrections: about a frame.
    static let settlingDelay = Duration.milliseconds(16)

    /// Shows `snapshot`'s text where it was shown. `didPlace` is told once the text is where it should be, and
    /// `addRoomBelow` how much room the note's end needs below it for the text near the end to go where it was.
    func show(_ snapshot: NoteViewSwitchSnapshot, isScrolledByHand: () -> Bool, bringIntoStack: (String) -> Void,
              scrollTo: (CGFloat) -> Void, didPlace: () -> Void, addRoomBelow: (CGFloat) -> Void) async {
        guard !snapshot.isAtTop, let topLocation = snapshot.topLocation, let (identifier, _) = position.block(containing: topLocation) else { return }
        if position.frame(ofBlock: identifier) == nil { bringIntoStack(identifier) }
        var stillCorrections = 0
        var offsetBeforeLastCorrection: CGFloat?
        for _ in 0..<Self.attemptLimit {
            do { try await clock.sleep(for: Self.settlingDelay) } catch { return }
            guard !isScrolledByHand() else { return }
            guard let distance = NoteViewSwitchPlacement.scrollDistance(showing: snapshot, incomingSpans: position.shownSpans()) else {
                bringIntoStack(identifier)
                continue
            }
            guard abs(distance) >= 0.5 else {
                // Where it should be: shown. Twice in a row: the stack has settled.
                didPlace()
                stillCorrections += 1
                if stillCorrections >= 2 { return }
                continue
            }
            stillCorrections = 0
            // Asked down and not moved: the view is at its end, where the editor scrolls further. Room is added below the
            // note's end for the text to go where the editor showed it.
            if distance > 0, let offsetAsked = offsetBeforeLastCorrection, abs(position.shownVerticalOffset - offsetAsked) < 0.5 {
                addRoomBelow(distance)
            }
            offsetBeforeLastCorrection = position.shownVerticalOffset
            scrollTo(max(0, position.shownVerticalOffset + distance))
        }
    }
}

extension MarkdownPreview {
    /// The anchor that puts the point a fraction down a row at the top of the view. A scroll to
    /// an anchor lines up the row's point at that fraction of its height with the view's point
    /// at the same fraction of its own, so the fraction asked for is not the anchor: for the
    /// row's top to be `fractionDown` of its height above the view's top, the anchor is
    /// `-fractionDown * rowHeight / (viewHeight - rowHeight)`. Nil for a row as tall as the view,
    /// which no anchor moves, or before the heights are known.
    static func anchor(showingAtTop fractionDown: Double, ofRowWithHeight rowHeight: CGFloat, inViewWithHeight viewHeight: CGFloat) -> UnitPoint? {
        guard rowHeight > 0, viewHeight > 0, abs(viewHeight - rowHeight) > 1 else { return nil }
        return UnitPoint(x: 0, y: -fractionDown * rowHeight / (viewHeight - rowHeight))
    }
}
