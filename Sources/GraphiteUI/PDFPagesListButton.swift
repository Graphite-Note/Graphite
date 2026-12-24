/**
 * File: PDFPagesListButton.swift
 * ------------------------------
 * Layer: UI
 * Description: The button that shows one side's list of a PDF's pages, and the menu of that PDF's writing guides.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// Shows or hides the list of pages of the PDF in one view of it.
struct PDFPagesListButton: View {
    let viewer: PDFSessionViewer

    /// Whether the button stands left of the pen, where each side of a split has its own, rather than in the window's
    /// toolbar: where the pen has left that toolbar too. A phone's bar has room for the pen alone.
    static func isBesidePen(usesDocumentControlRow: Bool, on device: SettingsDevice = .current) -> Bool {
        usesDocumentControlRow && device == .pad
    }

    var body: some View {
        let title = viewer.showsPagesList ? "Hide Pages" : "Show Pages"
        Button(title, systemImage: "square.grid.2x2") {
            withAnimation(GraphiteMotion.commandAnimation(for: .control)) { viewer.showsPagesList.toggle() }
        }
        .help(title)
    }
}

/// The lines or dots shown on one PDF's pages while it is written on.
struct PDFWritingGuidesMenu: View {
    @Bindable var guides: PDFWritingGuides

    var body: some View {
        Menu("Writing Guides", systemImage: "square.grid.3x3") {
            Picker("Writing Guides", selection: $guides.chosen.pattern) {
                ForEach(DrawingPaperPattern.allCases) { pattern in
                    Label(pattern == .plain ? "None" : pattern.title, systemImage: pattern.symbolName).tag(pattern)
                }
            }
            Picker("Spacing", selection: $guides.chosen.spacing) {
                ForEach(DrawingPaperSpacing.allCases) { spacing in Text(spacing.title).tag(spacing) }
            }
            .disabled(guides.chosen.pattern == .plain)
        }
    }
}
