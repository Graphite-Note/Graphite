/**
 * File: PDFPagesSidebar.swift
 * ---------------------------
 * Layer: UI
 * Description: The page thumbnails, outline and highlights of a PDF, with page selection and page commands, and PDFs dropped
 *              between the pages. A moved page travels to its place, and the rows make room for a dragged one.
 *
 * Authors: Bahey Shalash
 * Version: 0.20
 * Date: 30/12/2026
 */

import SwiftUI
import PDFKit
import UniformTypeIdentifiers
import GraphiteApple

/// Page thumbnails with selection and page actions, the PDF's outline and bookmarks, and its highlights.
struct PDFPagesSidebar: View {
    private enum Content: Hashable { case pages, outline, marks }
    private static let thumbnailSize = CGSize(width: 150, height: 200)
    private static let dragPreviewSize = CGSize(width: 75, height: 100)
    /// The page list's own coordinates, in which a drop's pointer and the rows' frames are compared.
    nonisolated private static let pageListSpace = "PDFPagesSidebar.pageList"

    @Bindable var session: PDFSession
    /// The side of the split whose page the list marks and moves (`PDFSessionViewer`); nil for the viewer in use.
    var viewer: PDFSessionViewer? = nil
    let commands: PDFPageCommands
    let renderer: PDFThumbnailRenderer
    /// Links to the marks, and the notes that hold them.
    var linkActions: PDFLinkActions?
    /// Called after a page is chosen to read, so a sheet that holds the list can close.
    var didChoosePage: (() -> Void)?
    @State private var content = Content.pages
    @State private var isSelecting = false
    @State private var selectedPages = PDFPageSelection()
    @State private var pageListDrop = PDFPageListDropTargeting()
    /// Which row is which page, kept through page changes.
    @State private var rowIdentity = PDFPageRowIdentity()
    /// The list's visible height, so a drop below the last page, in the list's empty space, still lands on the list.
    @State private var pageListHeight: CGFloat = 0
    @Environment(\.displayScale) private var displayScale
    #if os(macOS)
    @Environment(\.dragPasteboard) private var dragPasteboard
    #endif

    private var shownViewer: PDFSessionViewer { viewer ?? session.viewerInUse }
    /// The page this side shows.
    private var shownPageIndex: Int { shownViewer.pageIndex }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $content) {
                Text("Pages").tag(Content.pages)
                Text("Outline").tag(Content.outline)
                Text("Marks").tag(Content.marks)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)
            switch content {
            case .pages: pagesList
            case .outline: outlineList
            case .marks: PDFTextMarksPanel(session: session, viewer: shownViewer, linkActions: linkActions, didChoose: didChoosePage)
            }
        }
        .background(.background.secondary)
        .onChange(of: session.pageListVersion) { selectedPages.removePages(notIn: session.document) }
    }

    // MARK: Pages

    private var pagesList: some View {
        let bookmarkedPages = session.bookmarkedPageIndices
        // Reading the version refreshes the rows after pages are inserted, deleted, or moved.
        let pageListVersion = session.pageListVersion
        let placeholderSize = session.document.page(at: 0)?.thumbnailSize(fitting: Self.thumbnailSize) ?? Self.thumbnailSize
        let rows = rowIdentity.identifiers(for: session.document, version: pageListVersion, shownRows: pageListDrop.rowFrames.keys)
            .enumerated().map { pageIndex, identifier in PDFPageListRowPlace(id: identifier, pageIndex: pageIndex) }
        return VStack(spacing: 0) {
            ScrollViewReader { scrollProxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        // Only the rows on screen ask PDFKit for their page.
                        ForEach(rows) { place in
                            pageListRow(place, pageListVersion: pageListVersion, placeholderSize: placeholderSize,
                                        isBookmarked: bookmarkedPages.contains(place.pageIndex))
                        }
                    }
                    .padding(.vertical, 8)
                    .animation(GraphiteMotion.commandAnimation(for: .control), value: pageListVersion)
                    // A PDF dropped onto the list, also below the last page, inserts its pages where it is let go, and a
                    // page dragged within the list moves there (`PDFPageListDropDelegate`).
                    .frame(maxWidth: .infinity, minHeight: pageListHeight, alignment: .top)
                    .contentShape(Rectangle())
                    .overlay(alignment: .top) { PDFPageInsertionLine(targeting: pageListDrop) }
                    .onDrop(of: PDFPageListDropReader.acceptedTypes, delegate: pageListDropDelegate)
                    .coordinateSpace(.named(Self.pageListSpace))
                }
                .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in pageListHeight = height }
                // Follows the page in view from a view of its own: read here, each page turned
                // rebuilt every row of the list.
                .background {
                    PDFCurrentPageFollower(session: session, viewer: shownViewer, scrollProxy: scrollProxy,
                                           rowIdentifier: { [rowIdentity] pageIndex in rowIdentity.identifier(at: pageIndex) })
                }
            }
            Divider()
            selectionBar
        }
    }

    private func pageListRow(_ place: PDFPageListRowPlace, pageListVersion: Int, placeholderSize: CGSize, isBookmarked: Bool) -> some View {
        let pageIndex = place.pageIndex
        return PDFThumbnailListRow(document: session.document, pageIndex: pageIndex, pageListVersion: pageListVersion) { page in
            // Only the page that stands here now: a row out of sight keeps its old page until it appears again.
            let _ = session.document.page(at: pageIndex) === page ? rowIdentity.record(page, at: pageIndex) : ()
            pageRow(page: page, pageIndex: pageIndex, isBookmarked: isBookmarked)
        } placeholder: {
            VStack(spacing: 6) {
                Color.clear.frame(width: placeholderSize.width, height: placeholderSize.height)
                Text("\(pageIndex + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(8)
        }
        // Before the frame is read, which the offset therefore leaves where the row is laid out.
        .modifier(PDFPageListRoom(targeting: pageListDrop, pageIndex: pageIndex))
        // In the list's own coordinates, which scrolling does not change.
        .onGeometryChange(for: PDFPageListRowFrame.self) { geometry in
            PDFPageListRowFrame(pageIndex: pageIndex, frame: geometry.frame(in: .named(Self.pageListSpace)))
        } action: { row in
            pageListDrop.record(row, ofRow: place.id)
        }
        .onDisappear { pageListDrop.forget(row: place.id) }
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    private var pageListDropDelegate: PDFPageListDropDelegate {
        #if os(macOS)
        PDFPageListDropDelegate(session: session, commands: commands, targeting: pageListDrop, dragPasteboard: dragPasteboard)
        #else
        PDFPageListDropDelegate(session: session, commands: commands, targeting: pageListDrop)
        #endif
    }

    private func pageRow(page: PDFPage, pageIndex: Int, isBookmarked: Bool) -> some View {
        let isSelected = selectedPages.contains(page)
        return Button {
            if isSelecting {
                selectedPages.toggle(page)
            } else {
                session.go(to: pageIndex, in: shownViewer)
                didChoosePage?()
            }
        } label: {
            VStack(spacing: 6) {
                PDFSessionPageThumbnail(session: session, page: page, renderer: renderer, size: Self.thumbnailSize)
                    .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                    .overlay(alignment: .topTrailing) {
                        if isBookmarked {
                            Image(systemName: "bookmark.fill").foregroundStyle(.red).padding(4).accessibilityLabel("Bookmarked")
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if isSelecting {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                                .background(Circle().fill(.background))
                                .padding(6)
                        }
                    }
                PDFPageRowNumber(viewer: shownViewer, pageIndex: pageIndex)
            }
            .padding(8)
            .modifier(PDFCurrentPageHighlight(viewer: shownViewer, pageIndex: pageIndex, isSelecting: isSelecting))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Page \(pageIndex + 1)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            // A protected PDF is shown without changes, so its pages have no actions.
            if !session.isProtected {
                let pageIndices = selectedPages.pageIndices(forMenuOf: page, in: session.document)
                if pageIndices.count > 1 {
                    PDFPageActionsMenuContent(commands: commands, pageIndices: pageIndices, isBookmarked: false)
                } else {
                    pageMenu(for: pageIndex, isBookmarked: isBookmarked)
                }
            }
        }
        .draggable(PDFPageDragItem(sessionIdentifier: session.identifier, pageIndex: pageIndex)) {
            // Rendered at the row's size and shown smaller: the renderer keeps one image per
            // page whatever its size, so a small render would come back blurry in the row.
            PDFSessionPageThumbnail(session: session, page: page, renderer: renderer, size: Self.thumbnailSize)
                .scaleEffect(Self.dragPreviewSize.width / Self.thumbnailSize.width)
                .frame(width: Self.dragPreviewSize.width, height: Self.dragPreviewSize.height)
                // The row's own, so the preview finds the row's image: it is drawn once, before an image could be rendered.
                .environment(\.displayScale, displayScale)
                // The row dims while this drag is over the list.
                .onAppear { pageListDrop.draggedPageIndex = pageIndex }
        }
        .modifier(PDFPageDragEnd(targeting: pageListDrop))
    }

    @ViewBuilder private func pageMenu(for pageIndex: Int, isBookmarked: Bool) -> some View {
        Section {
            Button("Move Up", systemImage: "arrow.up") { commands.move(page: pageIndex, to: pageIndex - 1) }.disabled(pageIndex == 0)
            Button("Move Down", systemImage: "arrow.down") { commands.move(page: pageIndex, to: pageIndex + 1) }.disabled(pageIndex >= session.pageCount - 1)
        }
        Menu("Insert Page Before", systemImage: "arrow.up.doc") {
            ForEach(PaperTemplate.allCases) { template in
                Button(template.title, systemImage: template.symbolName) { commands.insertPaper(template, at: pageIndex) }
            }
            PDFLibraryPaperMenuItems(commands: commands, insertionIndex: pageIndex)
        }
        Menu("Insert Page After", systemImage: "arrow.down.doc") {
            ForEach(PaperTemplate.allCases) { template in
                Button(template.title, systemImage: template.symbolName) { commands.insertPaper(template, at: pageIndex + 1) }
            }
            PDFLibraryPaperMenuItems(commands: commands, insertionIndex: pageIndex + 1)
        }
        PDFPageActionsMenuContent(commands: commands, pageIndices: [pageIndex], isBookmarked: isBookmarked)
    }

    /// "1 page", "12 pages", "1,200 pages".
    static func pageCountText(_ pageCount: Int) -> String {
        pageCount == 1 ? "1 page" : "\(pageCount.formatted()) pages"
    }

    @ViewBuilder private var selectionBar: some View {
        HStack {
            if isSelecting {
                let selectedPageIndices = selectedPages.pageIndices(in: session.document)
                Menu {
                    PDFPageActionsMenuContent(commands: commands, pageIndices: selectedPageIndices,
                                              isBookmarked: selectedPageIndices.count == 1 && selectedPageIndices.first.map(session.bookmarkedPageIndices.contains) == true)
                } label: {
                    Label("\(selectedPageIndices.count) Selected", systemImage: "ellipsis.circle")
                        .contentTransition(.numericText(value: Double(selectedPageIndices.count)))
                        .animation(GraphiteMotion.animation(for: .control), value: selectedPageIndices.count)
                }
                .disabled(selectedPageIndices.isEmpty)
                .transition(.opacity)
                Spacer()
                Button("Done") { isSelecting = false; selectedPages.removeAll() }.bold()
                    .transition(GraphiteMotion.isReduced ? AnyTransition.opacity : .scale(scale: 0.8).combined(with: .opacity))
            } else if !session.isProtected {
                Button("Select") {
                    isSelecting = true
                    selectedPages = PDFPageSelection(pages: [session.document.page(at: shownPageIndex)].compactMap { page in page })
                }
                .transition(.opacity)
                Spacer()
                Text(Self.pageCountText(session.pageCount)).font(.caption).foregroundStyle(.secondary)
            } else {
                Spacer()
                Text(Self.pageCountText(session.pageCount)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .animation(GraphiteMotion.commandAnimation(for: .control), value: isSelecting)
    }

    // MARK: Outline

    @ViewBuilder private var outlineList: some View {
        let entries = session.outlineEntries
        if entries.isEmpty {
            ContentUnavailableView {
                Label("No Bookmarks", systemImage: "bookmark")
            } description: {
                Text("Bookmark a page from its menu. Bookmarks are saved in the PDF's outline, which other PDF apps show too.")
            } actions: {
                if !session.isProtected {
                    Button("Bookmark This Page") { commands.toggleBookmark(page: shownPageIndex) }
                }
            }
        } else {
            List(entries) { entry in
                Button {
                    session.go(to: entry, in: shownViewer)
                    didChoosePage?()
                } label: {
                    HStack {
                        if entry.isBookmark { Image(systemName: "bookmark.fill").foregroundStyle(.red).imageScale(.small) }
                        Text(entry.shownLabel).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer()
                        if let pageIndex = entry.pageIndex { Text("\(pageIndex + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                    }
                    .padding(.leading, CGFloat(entry.depth) * 14)
                    .contentShape(Rectangle())
                }
                .listRowButton()
                .disabled(entry.pageIndex == nil)
                .contextMenu {
                    if !session.isProtected {
                        Button(entry.isBookmark ? "Remove Bookmark" : "Remove from Outline", systemImage: "trash", role: .destructive) {
                            commands.removeOutlineEntry(entry)
                        }
                    }
                }
            }
            .listStyle(.plain)
        }
    }
}

/// The pages chosen in the sidebar's Select mode. Pages are kept as objects, not indices,
/// so inserting, duplicating, moving, or deleting pages never moves the selection onto
/// pages the user did not choose.
struct PDFPageSelection {
    private var pagesByIdentifier: [ObjectIdentifier: PDFPage] = [:]

    init(pages: [PDFPage] = []) {
        for page in pages { pagesByIdentifier[ObjectIdentifier(page)] = page }
    }

    func contains(_ page: PDFPage) -> Bool { pagesByIdentifier[ObjectIdentifier(page)] != nil }

    mutating func toggle(_ page: PDFPage) {
        let identifier = ObjectIdentifier(page)
        if pagesByIdentifier[identifier] == nil { pagesByIdentifier[identifier] = page } else { pagesByIdentifier[identifier] = nil }
    }

    mutating func removeAll() { pagesByIdentifier.removeAll() }

    /// Forgets deleted pages. The selection holds its pages, so a deleted page's object
    /// cannot be reused for a new page while it is selected.
    mutating func removePages(notIn document: PDFDocument) {
        pagesByIdentifier = pagesByIdentifier.filter { _, page in document.index(for: page) != NSNotFound }
    }

    /// Where the selected pages are now, in page order, leaving out deleted pages.
    func pageIndices(in document: PDFDocument) -> [Int] {
        pagesByIdentifier.values.map(document.index(for:)).filter { pageIndex in pageIndex != NSNotFound }.sorted()
    }

    /// The pages the menu of `page` acts on: every selected one when it is among them, as the file list's menu does, else
    /// that page alone.
    func pageIndices(forMenuOf page: PDFPage, in document: PDFDocument) -> [Int] {
        contains(page) ? pageIndices(in: document) : [document.index(for: page)]
    }
}

/// Keeps the page in view in the middle of the list as pages are turned, once turning
/// pauses: scrolling a lazy list to a row walks the whole list, and doing it for every page
/// of a quick run through the PDF took most of each page turn's time.
struct PDFCurrentPageFollower: View {
    let session: PDFSession
    /// The side whose page is followed; nil for the session's viewer in use.
    var viewer: PDFSessionViewer? = nil
    let scrollProxy: ScrollViewProxy
    /// The list's identifier of a page's row, where the list gives rows another than the page index.
    var rowIdentifier: (Int) -> Int? = { pageIndex in pageIndex }
    private static let followDelay = Duration.milliseconds(150)
    @State private var hasAppeared = false

    var body: some View {
        Color.clear
            .onAppear {
                hasAppeared = true
                scrollToCurrentPage(animated: false)
            }
            // A scroll asked for before the list has a height is lost, and the list stays at page 1:
            // the list appearing before its first layout, as on a busy machine, is scrolled again
            // once it has a height.
            .onGeometryChange(for: Bool.self) { geometry in geometry.size.height > 0 } action: { hasHeight in
                if hasHeight { scrollToCurrentPage(animated: false) }
            }
            .task(id: shownPageIndex) {
                guard hasAppeared else { return }
                do { try await Task.sleep(for: Self.followDelay) } catch { return }
                scrollToCurrentPage(animated: true)
            }
    }

    private func scrollToCurrentPage(animated: Bool) {
        // A row asks PDFKit for its page only when it shows (`PDFThumbnailListRow`), so a jump does not ask for those on the way.
        guard session.document.pageCount > shownPageIndex else { return }
        withAnimation(animated ? GraphiteMotion.animation(for: .surface) : nil) { scrollProxy.scrollTo(rowIdentifier(shownPageIndex) ?? shownPageIndex, anchor: .center) }
    }

    private var shownPageIndex: Int { (viewer ?? session.viewerInUse).pageIndex }
}

/// A row's page number, in the accent color for the page in view. Each row reads the page
/// in view itself, so a page turned redraws the rows on screen, not the whole list.
private struct PDFPageRowNumber: View {
    let viewer: PDFSessionViewer
    let pageIndex: Int

    var body: some View {
        Text("\(pageIndex + 1)")
            .font(.caption.monospacedDigit())
            .foregroundStyle(pageIndex == viewer.pageIndex ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
    }
}

/// The tinted background behind the row of the page in view, outside Select mode.
private struct PDFCurrentPageHighlight: ViewModifier {
    let viewer: PDFSessionViewer
    let pageIndex: Int
    let isSelecting: Bool

    func body(content: Content) -> some View {
        content.background(pageIndex == viewer.pageIndex && !isSelecting ? AnyShapeStyle(.tint.opacity(0.14)) : AnyShapeStyle(.clear),
                           in: RoundedRectangle(cornerRadius: 10))
    }
}

/// A page thumbnail that reads the page's appearance version itself, so a stroke on one
/// page re-evaluates only that page's row and not the whole list.
private struct PDFSessionPageThumbnail: View {
    let session: PDFSession
    let page: PDFPage
    let renderer: PDFThumbnailRenderer
    let size: CGSize

    var body: some View {
        PDFPageThumbnail(page: page, version: session.appearanceVersion(of: page), renderer: renderer, size: size)
    }
}

/// A page dragged within the sidebar to reorder it, let go where the list's line shows (`PDFPageListDropDelegate`). The
/// index means something only in the PDF it came from, so the payload names that session and has a type of its own,
/// which other apps and other drop targets do not accept.
struct PDFPageDragItem: Codable, Transferable {
    let sessionIdentifier: UUID
    let pageIndex: Int
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .graphitePDFPage)
    }
}

extension UTType {
    /// Used only for drags inside Graphite. Like the vault item and tab types, it must be
    /// declared in the app's Info.plist for drops to accept it.
    static let graphitePDFPage = UTType(exportedAs: "com.graphite.study.pdf-page", conformingTo: .data)
}

/// Forgets the dragged page with its drag, or a page of another PDF dragged over the list later would dim that row.
/// Before iOS 27 nothing says when a drag has ended, and the page is kept until the next one.
private struct PDFPageDragEnd: ViewModifier {
    let targeting: PDFPageListDropTargeting

    func body(content: Content) -> some View {
        if #available(iOS 27.0, macOS 26.0, *) {
            content.onDragSessionUpdated { drag in
                if case .ended = drag.phase { targeting.draggedPageIndex = nil }
            }
        } else {
            content
        }
    }
}
