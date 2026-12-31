/**
 * File: PDFPagesListButton.swift
 * ------------------------------
 * Layer: UI
 * Description: The button that shows one side's list of a PDF's pages, the page number that goes to another page, and the
 *              menu of that PDF's writing guides.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 31/12/2026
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
        Button(title, toolbarSymbol: "square.grid.2x2") {
            withAnimation(GraphiteMotion.commandAnimation(for: .control)) { viewer.showsPagesList.toggle() }
        }
        .help(title)
    }
}

/// The page one view of a PDF shows, beside the button of its pages; a tap asks for the number of the page to go to.
struct PDFPageNumberButton: View {
    let session: PDFSession
    let viewer: PDFSessionViewer
    @State private var asksForPage = false

    var body: some View {
        Button { asksForPage = true } label: {
            Text(verbatim: "\(viewer.pageIndex + 1)/\(session.pageCount)")
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                // The digits roll to the page scrolled to.
                .contentTransition(.numericText(value: Double(viewer.pageIndex + 1)))
                .animation(GraphiteMotion.animation(for: .control), value: viewer.pageIndex)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 7)
                .frame(minWidth: 34, minHeight: 26)
                .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .help("Go to Page")
        .accessibilityLabel("Page \(viewer.pageIndex + 1) of \(session.pageCount)")
        .accessibilityHint("Asks for the page to go to")
        .popover(isPresented: $asksForPage) {
            PDFPageJumpField(pageCount: session.pageCount, currentPageNumber: viewer.pageIndex + 1) { pageNumber in
                session.go(to: pageNumber - 1, in: viewer)
                asksForPage = false
            }
            .padding(16)
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// The page number of a side's PDF in its tab bar, where the row of the Pencil's tools has no room for it
/// (`DocumentToolbarLayout.pageNumberPlace`).
struct TabBarPageNumber: View {
    let tab: WorkspaceTab
    let document: TabDocument

    var body: some View {
        // A tab whose file is still loading has the sessions of the file before it.
        if tab.path != nil, document.loadedPath == tab.path, let session = document.pdfSession, !session.isProtected {
            PDFPageNumberButton(session: session, viewer: document.pdfViewer)
                .buttonStyle(.borderless)
                .tint(.secondary)
                .padding(.horizontal, 4)
        }
    }
}

/// The lines or dots shown on one PDF's pages while it is written on.
struct PDFWritingGuidesMenu: View {
    @Binding var guides: WritingGuides

    var body: some View {
        Menu("Writing Guides", systemImage: "square.grid.3x3") {
            Picker("Writing Guides", selection: $guides.pattern) {
                ForEach(DrawingPaperPattern.allCases) { pattern in
                    Label(pattern == .plain ? "None" : pattern.title, systemImage: pattern.symbolName).tag(pattern)
                }
            }
            Picker("Spacing", selection: $guides.spacing) {
                ForEach(DrawingPaperSpacing.allCases) { spacing in Text(spacing.title).tag(spacing) }
            }
            .disabled(guides.pattern == .plain)
        }
    }
}
