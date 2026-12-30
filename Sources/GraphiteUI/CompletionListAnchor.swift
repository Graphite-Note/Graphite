/**
 * File: CompletionListAnchor.swift
 * --------------------------------
 * Layer: UI
 * Description: Where the open list of suggestions was put: its side of the cursor's line and the cursor's place across
 *              the line when it opened, held until the list closes so it neither jumps across the line nor slides
 *              along it while the query is typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import CoreGraphics
import GraphiteCore

/// What an open list keeps from where it was first put.
struct CompletionListAnchor: Equatable {
    let opensAbove: Bool
    let caretX: CGFloat
}

/// Holds an open list's anchor for the overlay. A class that nothing observes: it is written while the overlay's body
/// lays the list out, which must not ask for another update.
@MainActor
final class CompletionListHold {
    private var listStart: Int?
    private var anchor: CompletionListAnchor?

    /// Lays the list out with what it was first given, or gives it its anchor now. A list of another query, told by where
    /// its text starts, is placed afresh.
    func placement(listStart newListStart: Int?, caret: CGRect,
                   layOut: (CompletionListAnchor?) -> CompletionPopupPlacement) -> CompletionPopupPlacement {
        if newListStart != listStart {
            listStart = newListStart
            anchor = nil
        }
        let placement = layOut(anchor)
        // The side can change when the one held has no room left; the place across the line stays.
        anchor = CompletionListAnchor(opensAbove: placement.opensAbove, caretX: anchor?.caretX ?? caret.minX)
        return placement
    }

    /// The list closed: the next one is placed afresh.
    func release() {
        listStart = nil
        anchor = nil
    }
}

extension CompletionContext {
    /// Where the text the suggestions are for starts in the note; nil for community plugins', which give none.
    var listStart: Int? {
        switch self {
        case .link(let query): query.replacementRange.location
        case .tag(_, let replacementRange), .propertyName(_, let replacementRange, _), .propertyValue(_, _, let replacementRange, _):
            replacementRange.location
        case .slashCommand(let query): query.replacementRange.location
        case .pluginSuggestion: nil
        }
    }
}
