/**
 * File: WarningStripMotion.swift
 * ------------------------------
 * Layer: UI
 * Description: How a warning strip over a document comes and goes: down from under the bar, with the document moving
 *              to make room, rather than there in one frame.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

extension View {
    /// On a strip: it slides from the top and fades, or only fades under Reduce Motion.
    func arrivesAsWarningStrip() -> some View {
        transition(GraphiteMotion.slide(from: .top).combined(with: .opacity))
    }

    /// On the column that holds a strip and its document: `shownStrips` says which strips show, and the column moves as
    /// that changes. What a document opens with is there at once, also where the pane is used again for another one.
    func makesRoomForWarningStrips(_ shownStrips: some Equatable, of document: some Equatable) -> some View {
        modifier(RoomForWarningStrips(document: document, shownStrips: shownStrips))
    }
}

/// Which strips show over which document.
struct WarningStripsShown<Document: Equatable, Strips: Equatable>: Equatable {
    let document: Document
    let strips: Strips

    /// Whether going from `previous` to this is a strip coming or going, rather than another document.
    func isAChangeOfStrips(from previous: Document) -> Bool { previous == document }
}

private struct RoomForWarningStrips<Document: Equatable, Strips: Equatable>: ViewModifier {
    let shown: WarningStripsShown<Document, Strips>
    /// The document of the last update, which is still the old one in the update that brings another.
    @State private var lastDocument: Document

    init(document: Document, shownStrips: Strips) {
        shown = WarningStripsShown(document: document, strips: shownStrips)
        _lastDocument = State(initialValue: document)
    }

    func body(content: Content) -> some View {
        content
            .animation(shown.isAChangeOfStrips(from: lastDocument) ? GraphiteMotion.animation(for: .control) : nil, value: shown)
            .onChange(of: shown.document) { _, document in lastDocument = document }
    }
}
