/**
 * File: PDFTextMarksPanel.swift
 * -----------------------------
 * Layer: UI
 * Description: The list of a PDF's highlights beside its pages: the marked text by page, and the notes that link to each.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import GraphiteApple
import GraphiteCore
import PDFKit
import SwiftUI

/// A link in a note to a rectangle of the PDF's page.
struct PDFPlaceNoteLink: Identifiable, Equatable {
    let note: VaultPath
    let noteName: String
    /// Zero-based.
    let pageIndex: Int
    let region: CGRect
    /// The link's line in the note.
    let match: SearchMatch
    var id: Self { self }

    static func == (first: PDFPlaceNoteLink, second: PDFPlaceNoteLink) -> Bool {
        first.note == second.note && first.match == second.match && first.region == second.region && first.pageIndex == second.pageIndex
    }
}

extension PDFPlaceNoteLink: Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(note)
        hasher.combine(match)
    }
}

/// The workspace's part in the list of a PDF's marks: the notes that link to them.
struct PDFMarkNoteActions {
    /// Moves with every change of a note (`WorkspaceModel.indexVersion`).
    let indexVersion: () -> Int
    let linksToMarks: @MainActor () async -> [PDFPlaceNoteLink]
    let open: @MainActor (PDFPlaceNoteLink) -> Void
}

/// The highlights, underlines and strikethroughs of a PDF by page, each with the notes that link to it.
struct PDFTextMarksPanel: View {
    let session: PDFSession
    let viewer: PDFSessionViewer
    let linkActions: PDFLinkActions?
    /// Called after a mark or a note is chosen, so a sheet that holds the list can close.
    var didChoose: (() -> Void)?
    @State private var list = PDFTextMarkList()
    @State private var noteLinks: [PDFPlaceNoteLink] = []

    private struct Version: Equatable {
        let marks: Int
        let pages: Int
    }

    var body: some View {
        content
            .task(id: Version(marks: session.pageEdits.textMarks.version, pages: session.pageListVersion)) { await list.update(from: session) }
            .task(id: linkActions?.markNotes?.indexVersion()) {
                guard let markNotes = linkActions?.markNotes else { return }
                let links = await markNotes.linksToMarks()
                if !Task.isCancelled, links != noteLinks { noteLinks = links }
            }
    }

    @ViewBuilder private var content: some View {
        if !list.entries.isEmpty {
            List {
                ForEach(pages, id: \.pageIndex) { page in
                    Section("Page \(page.pageIndex + 1)") {
                        ForEach(page.marks) { mark in row(for: mark) }
                    }
                }
            }
            .listStyle(.plain)
        } else if list.isRead {
            ContentUnavailableView("No Highlights", systemImage: "highlighter",
                                   description: Text("Highlighted, underlined and struck-through text of this PDF is listed here."))
                .modifier(EmptyStateBounce())
        } else {
            Color.clear
        }
    }

    private var pages: [(pageIndex: Int, marks: [PDFTextMarkEntry])] {
        list.entries.reduce(into: []) { pages, mark in
            if pages.last?.pageIndex == mark.markedText.pageIndex {
                pages[pages.count - 1].marks.append(mark)
            } else {
                pages.append((mark.markedText.pageIndex, [mark]))
            }
        }
    }

    private func links(to mark: PDFTextMarkEntry) -> [PDFPlaceNoteLink] {
        noteLinks.filter { link in mark.isNamed(by: link.region, onPage: link.pageIndex) }
    }

    // MARK: Rows

    private func row(for mark: PDFTextMarkEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5).fill(Color(mark.color.platformColor)).frame(width: 3)
            VStack(alignment: .leading, spacing: 6) {
                Button { show(mark) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(mark.shownText).font(.callout).lineLimit(5)
                            .foregroundStyle(mark.markedText.text.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                        if let comment = mark.comment { Text(comment).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(mark.kind.title): \(mark.shownText)")
                .accessibilityHint("Shows it on its page")
                ForEach(links(to: mark)) { link in noteLinkRow(link) }
            }
        }
        .contextMenu { menu(for: mark) }
    }

    private func noteLinkRow(_ link: PDFPlaceNoteLink) -> some View {
        Button {
            didChoose?()
            linkActions?.markNotes?.open(link)
        } label: {
            Label(link.noteName, systemImage: "doc.text").font(.caption).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Linked from \(link.noteName)")
        .accessibilityHint("Opens the note at the link")
    }

    @ViewBuilder private func menu(for mark: PDFTextMarkEntry) -> some View {
        if let linkActions {
            Button(PDFLinkActions.copyLinkTitle(for: mark.kind), systemImage: "link") { linkActions.copyTextLink(mark.markedText) }
            if !mark.markedText.text.isEmpty {
                Button("Copy as Quote", systemImage: "text.quote") { linkActions.copyQuote(mark.markedText) }
                if let quoteInNote = linkActions.quoteInNote, let noteName = linkActions.noteName {
                    Button("Quote in “\(noteName)”", systemImage: "text.badge.plus") { quoteInNote(mark.markedText) }
                }
            }
        }
        if !session.isProtected {
            Divider()
            Button("Remove \(mark.kind.title)", systemImage: "trash", role: .destructive) { remove(mark) }
        }
    }

    private func show(_ mark: PDFTextMarkEntry) {
        didChoose?()
        guard let page = session.document.page(at: mark.markedText.pageIndex),
              let region = PDFLinkedRegion(mark.markedText.region, on: page) else { return session.go(to: mark.markedText.pageIndex, in: viewer) }
        viewer.show(PDFLinkedPlace(page: page, target: .region(region)), of: session)
    }

    private func remove(_ mark: PDFTextMarkEntry) {
        guard let found = PDFTextMarkList.annotation(of: mark, in: session.document) else { return }
        do { try session.removeMarkup(found.annotation, on: found.page) } catch { session.errorMessage.report(error) }
    }
}

extension PDFTextMarkEntry {
    /// The marked words on one line each; a mark over a scan has none.
    var shownText: String {
        let words = markedText.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.isEmpty ? "\(kind.title) without text" : words
    }
}
