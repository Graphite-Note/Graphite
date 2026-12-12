/**
 * File: MatchingLineBackground.swift
 * ----------------------------------
 * Layer: UI
 * Description: How a matching line stands under its note in the sidebar's search results and the inspector's backlinks:
 *              a tile on a touch screen, an indented line on the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

import SwiftUI

extension View {
    /// A tile under each line on a touch screen, a target for a finger. On the Mac the lines stand under the note's name,
    /// indented, as Xcode's find results do: a tile inside the row's own highlight read as a card in a card (2026-12-12).
    @ViewBuilder func matchingLineBackground() -> some View {
        #if os(macOS)
        padding(.leading, 8).padding(.vertical, 2)
        #else
        padding(.horizontal, 7).padding(.vertical, 5)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
        #endif
    }
}
