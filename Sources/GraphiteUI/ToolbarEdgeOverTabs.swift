/**
 * File: ToolbarEdgeOverTabs.swift
 * -------------------------------
 * Layer: UI
 * Description: The background behind the iPad's toolbar and the line under it, over a row of tabs: one surface from one edge of the
 *              documents area to the other.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import SwiftUI

#if canImport(UIKit)
/// Draws the toolbar's background and the line under it across the documents area, both sides of a split together.
///
/// The system draws them for a scroll view that touches the toolbar, and only as wide as that scroll view. Under the toolbar that
/// is the row of tabs, which leaves room for the buttons beside it, so both ended in the middle of the toolbar's own buttons
/// (HUNT-2010). The row of tabs therefore hides the system's (`hidesOwnToolbarEdge`).
struct ToolbarEdgeOverTabs: ViewModifier {
    /// False where no row of tabs lies under a toolbar: a document that goes up to the toolbar has the system's edge, as wide as itself.
    let isShown: Bool
    /// What the system's edge adds to a black page, and nothing to a white one (measured in the simulator, iPadOS 27.2).
    private static let lift = Color.white.opacity(0.03)

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if isShown {
                Hairline()
                    .background(Self.lift, ignoresSafeAreaEdges: .top)
                    .background(GraphiteChrome.barBackground, ignoresSafeAreaEdges: .top)
                    .allowsHitTesting(false)
            }
        }
    }
}
#endif

extension View {
    /// For the row of tabs: `ToolbarEdgeOverTabs` draws the toolbar's edge on the iPad.
    func hidesOwnToolbarEdge() -> some View {
        #if canImport(UIKit)
        scrollEdgeEffectHidden(true, for: .top)
        #else
        self
        #endif
    }
}
