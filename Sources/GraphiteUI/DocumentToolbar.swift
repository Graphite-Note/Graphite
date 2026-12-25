/**
 * File: DocumentToolbar.swift
 * ---------------------------
 * Layer: UI
 * Description: The toolbar of the document in front, which on the Mac makes way for the tab overview's own while that shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import SwiftUI

/// The tab overview covers the document, whose tools then do nothing anyone sees and pushed the overview's search field and
/// Done into the toolbar's overflow menu in a narrow window (HUNT-1919). Only this modifier reads the overview's model, so
/// showing it does not evaluate the document's view again.
struct DocumentToolbar<Items: ToolbarContent>: ViewModifier {
    @ToolbarContentBuilder let items: Items
    @Environment(TabOverviewModel.self) private var tabOverview: TabOverviewModel?

    /// On the iPad and the iPhone the overview covers the bar as well.
    private var isUnderTheTabOverview: Bool {
        #if os(macOS)
        tabOverview?.isPresented == true
        #else
        false
        #endif
    }

    func body(content: Content) -> some View {
        content.toolbar { if !isUnderTheTabOverview { items } }
    }
}
