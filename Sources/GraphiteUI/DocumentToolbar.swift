/**
 * File: DocumentToolbar.swift
 * ---------------------------
 * Layer: UI
 * Description: The toolbar of the document in front, which on the Mac makes way for the tab overview's own while that shows
 *              and at a launch comes once the document has been drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import SwiftUI

/// The tab overview covers the document, whose tools then do nothing anyone sees and pushed the overview's search field and
/// Done into the toolbar's overflow menu in a narrow window (HUNT-1919). Only this modifier reads the overview's model, so
/// showing it does not evaluate the document's view again.
struct DocumentToolbar<Items: ToolbarContent>: ViewModifier {
    @ToolbarContentBuilder let items: Items
    @Environment(TabOverviewModel.self) private var tabOverview: TabOverviewModel?
    #if os(macOS)
    @Environment(DocumentsOnTheirWay.self) private var documentsOnTheirWay: DocumentsOnTheirWay?
    #endif

    /// On the iPad and the iPhone the overview covers the bar as well.
    private var isUnderTheTabOverview: Bool {
        #if os(macOS)
        tabOverview?.isPresented == true
        #else
        false
        #endif
    }

    /// Making a Mac toolbar's buttons takes longer than drawing the note, so a launch draws the note first.
    private var waitsForTheFirstFile: Bool {
        #if os(macOS)
        documentsOnTheirWay?.isFirstFileAwaited == true
        #else
        false
        #endif
    }

    func body(content: Content) -> some View {
        content.toolbar { if !isUnderTheTabOverview && !waitsForTheFirstFile { items } }
    }
}
