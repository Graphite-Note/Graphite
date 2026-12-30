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
    /// that changes. What a document opens with is there at once.
    func makesRoomForWarningStrips(_ shownStrips: some Equatable) -> some View {
        animation(GraphiteMotion.animation(for: .control), value: shownStrips)
    }
}
