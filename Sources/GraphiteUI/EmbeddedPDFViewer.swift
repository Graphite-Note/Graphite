/**
 * File: EmbeddedPDFViewer.swift
 * -----------------------------
 * Layer: UI
 * Description: An Obsidian-style PDF embed for `![[lecture.pdf]]` in the reading view: a framed,
 *
 * Authors: Bahey Shalash
 * Version: 0.20
 * Date: 15/12/2026
 */

import SwiftUI
import PDFKit
import GraphiteCore
import GraphiteApple
#if canImport(UIKit)
import UIKit
#endif

/// An Obsidian-style PDF embed for `![[lecture.pdf]]` in the reading view: a framed,
/// scrollable viewer of every page with thumbnails, zoom, a page field, and in-place
/// annotation that saves through the same session as the PDF pane.
///
/// The PDF loads when the embed scrolls into view and is saved and released shortly after
/// it leaves, so a note with many embeds keeps only the visible ones in memory.
struct EmbeddedPDFViewer: View {
    /// A viewer that is scrolled away only briefly keeps its document.
    private static let releaseDelay = Duration.seconds(1.5)
    private static let zoomStep: CGFloat = 1.25
    private static let thumbnailSize = CGSize(width: 76, height: 100)

    let location: URL
    let startPageNumber: Int?
    /// From `#height=N`; nil shows the page it opens at whole, at the column's width (`EmbeddedPDFPageFit`).
    let height: CGFloat?
    /// Changes when files the vault shows change; the embed then shows this PDF as saved
    /// elsewhere, such as from its own tab, unless it has annotations not saved yet.
    let drawingVersion: Int
    /// Opens the PDF in the full PDF pane at a zero-based page index.
    let openInPane: (Int) -> Void

    /// The window's registry of embedded PDFs (`EmbeddedPDFSessions`).
    @Environment(\.embeddedPDFSessions) private var windowSessions
    /// For an embed shown outside any window's workspace, as in a preview: a registry of
    /// its own, saving with no vault.
    @State private var standaloneSessions = EmbeddedPDFSessions()
    private var sessions: EmbeddedPDFSessions { windowSessions ?? standaloneSessions }
    @State private var session: PDFSession?
    @State private var loadingError: String?
    @State private var isVisible = false
    @State private var loadGeneration = 0
    /// Where the viewer was when its file was read again, as when a sync replaced the PDF
    /// with one annotated on another device; the new version opens there, not at its start.
    @State private var placeKeptThroughReload: PDFPagePlace?
    @State private var isAnnotating = false
    /// Other embeds of the PDF are saved, and a stale copy refreshed, before annotating starts.
    @State private var isPreparingToAnnotate = false
    @State private var showsThumbnails = false
    @State private var pageText = ""
    /// The page field's text when it was focused; leaving it unchanged does not navigate.
    @State private var pageTextWhenEditingBegan: String?
    @State private var showsReloadConfirmation = false
    @State private var conflictNotice: ConflictNotice?
    @State private var thumbnailRenderer = PDFThumbnailRenderer()
    @FocusState private var isEditingPageNumber: Bool
    @AppStorage(PDFAnnotationPreferenceKey.drawsWithFinger) private var drawsWithFinger = SettingsDevice.current.drawsWithFingerByDefault
    @AppStorage(PDFAnnotationPreferenceKey.drawsShapes) private var drawsShapes = false
    @AppStorage(PDFAnnotationPreferenceKey.writingGuidePattern) private var writingGuidePattern = DrawingPaperPattern.plain
    @AppStorage(PDFAnnotationPreferenceKey.writingGuideSpacing) private var writingGuideSpacing = DrawingPaperSpacing.standard
    /// The mark the iPad's text highlighter makes (`PDFTextHighlighterStyleChoices`).
    @AppStorage(PDFAnnotationPreferenceKey.markupStyle) private var markupStyle = PDFMarkupStyle.default
    #if canImport(UIKit)
    @AppStorage(PencilToolbarStyle.preferenceKey) private var toolbarStyle = PencilToolbarStyle.floating
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var toolbox = PencilToolbox.shared
    @State private var pictureSource: PDFPictureSource?
    /// The fixed bar takes the place of the floating palette; a phone's compact layout keeps the palette.
    private var usesFixedToolbar: Bool { toolbarStyle.shown(horizontalSizeClass: horizontalSizeClass, isPhone: PencilToolbarStyle.isPhone) == .fixed }
    #endif
    @Environment(\.scenePhase) private var scenePhase
    /// The note this PDF is embedded in, where the lasso's pictures of its pages go.
    @Environment(\.lassoNoteDestination) private var noteDestination

    /// What the conflict banner says instead of its default text.
    private enum ConflictNotice {
        /// Names the copy while it still holds every annotation made in this embed.
        case savedCopy(fileName: String, changeVersion: Int)
        case resolveBeforeOpeningPane
    }

    /// - Parameters:
    ///   - startPageNumber: One-based page to show first, from `#page=N`.
    ///   - height: Viewer height in points, from `#height=N`; without it the viewer is as tall as
    ///     its toolbar and the page it opens at, shown whole at the viewer's width.
    ///   - openInPane: Opens the PDF in the full PDF pane at the page shown here.
    init(location: URL, startPageNumber: Int? = nil, height: CGFloat? = nil, drawingVersion: Int = 0, openInPane: @escaping (Int) -> Void) {
        self.location = location
        self.startPageNumber = startPageNumber
        self.height = height.map { requestedHeight in min(max(requestedHeight, CGFloat(PDFEmbedOptions.minimumHeight)), CGFloat(PDFEmbedOptions.maximumHeight)) }
        self.drawingVersion = drawingVersion
        self.openInPane = openInPane
    }

    var body: some View {
        VStack(spacing: 0) {
            adaptiveToolbar
            Divider()
            statusBanner
            #if canImport(UIKit)
            if let session, isAnnotating, !session.isProtected, usesFixedToolbar {
                PencilToolbar(toolbox: toolbox, drawsShapes: $drawsShapes,
                              addImage: { pictureSource = .photoLibrary }, undoAvailability: session.undoAvailability, offersTextBoxes: true,
                              offersTextMarking: true)
            }
            #endif
            content
            #if canImport(UIKit)
            // A selected picture's commands float beside it (`PDFPictureToolbar`).
            if let session, isAnnotating, session.selectedPicture == nil, session.textBoxActivity != .idle {
                PDFTextBoxArrangementBar(session: session)
            }
            #endif
        }
        #if canImport(UIKit)
        .modifier(EmbeddedPDFPictureAdding(session: session, source: $pictureSource))
        // Taking up a tool ends arranging a picture.
        .onChange(of: toolbox.selection) { _, _ in session?.selectedPicture = nil; session?.textBoxActivity = .idle }
        #endif
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .background(.background.secondary)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
        .onDisappear { scheduleRelease() }
        // Reading blocks keep their row when the note changes above them, so the place can name another PDF.
        .onChange(of: location) { _, _ in showAnotherPDF() }
        // Runs each time the embed appears, and again after a reload.
        .task(id: loadGeneration) {
            isVisible = true
            await loadIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            guard let session else { return }
            Task {
                do {
                    if phase == .active {
                        if try await session.hasChangedExternally(), !session.hasUnsavedChanges { reload() }
                    } else {
                        try await Self.withBackgroundTime { try await session.save() }
                    }
                } catch {
                    session.errorMessage.report(error)
                }
            }
        }
        // Live Preview keeps this view when a file changes, where it used to make it again.
        .onChange(of: drawingVersion) {
            guard let session else { return }
            Task {
                do {
                    if try await session.hasChangedExternally(), !session.hasUnsavedChanges { reload() }
                } catch {
                    session.errorMessage.report(error)
                }
            }
        }
        // The page field follows the page in view from a view of its own: read in this
        // body, each page turned rebuilt the whole viewer and its PDF view's update.
        .background {
            if let session {
                PDFPageFieldFollower(session: session, isEditing: isEditingPageNumber) { pageIndex in pageText = "\(pageIndex + 1)" }
            }
        }
        // A released or replaced document takes its thumbnails with it. A new one is mapped
        // before its first save replaces the file it was read from.
        .onChange(of: session.map { session in ObjectIdentifier(session) }) { _, _ in
            thumbnailRenderer.removeThumbnails()
            if let session { thumbnailRenderer.prepare(for: session.document) }
        }
        // Another embed of this PDF started annotating; only one edits it at a time.
        .onChange(of: sessions.annotatingSession(at: location)) { _, annotatingSession in
            if isAnnotating, let session, annotatingSession != ObjectIdentifier(session) { isAnnotating = false }
        }
        .confirmationDialog("Discard your annotations in this embed and show the version saved by the other app?", isPresented: $showsReloadConfirmation, titleVisibility: .visible) {
            Button("Use Other Version", role: .destructive) { reload() }
        }
    }

    // MARK: Toolbar

    /// The bar is the phone's (`EmbeddedPDFPhoneToolbar`) on a phone's compact width, the wide one elsewhere.
    @ViewBuilder private var adaptiveToolbar: some View {
        #if canImport(UIKit)
        if usesPhoneToolbar { phoneToolbar } else { toolbar }
        #else
        toolbar
        #endif
    }


    private var toolbar: some View {
        HStack(spacing: 4) {
            Group {
                toolbarButton(showsThumbnails ? "Hide Thumbnails" : "Show Thumbnails", systemImage: "sidebar.left", isActive: showsThumbnails) {
                    withAnimation(GraphiteMotion.animation(for: .control)) { showsThumbnails.toggle() }
                }
                toolbarButton("Zoom Out", systemImage: "minus.magnifyingglass") { zoom(by: 1 / Self.zoomStep) }
                toolbarButton("Zoom In", systemImage: "plus.magnifyingglass") { zoom(by: Self.zoomStep) }
                pageField
            }
            .disabled(session == nil)
            Spacer(minLength: 8)
            Text(location.deletingPathExtension().lastPathComponent)
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            if let session, session.isSaving || session.hasUnsavedChanges {
                Text(session.isSaving ? "Saving…" : "Edited").font(.caption2).foregroundStyle(.secondary)
            }
            #if canImport(UIKit)
            toolbarButton(isAnnotating ? "Stop Annotating" : "Annotate", systemImage: isAnnotating ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle", isActive: isAnnotating) {
                if isAnnotating {
                    stopAnnotating()
                } else if let session {
                    startAnnotating(session)
                }
            }
            // Annotating can always be stopped, also after a conflict appeared meanwhile.
            .disabled(session == nil || isPreparingToAnnotate || (!isAnnotating && !canStartAnnotating))
            if let session, isAnnotating, !session.isProtected {
                Menu("Add Image", systemImage: "photo.badge.plus") {
                    PDFAddImageMenuContent(session: session, source: $pictureSource)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(width: 32, height: 32)
            }
            #endif
            toolbarButton("Open in PDF View", systemImage: "arrow.up.left.and.arrow.down.right") { openFullPane() }
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        // A bar stops growing at the largest standard text size, as the system's bars do,
        // so its buttons stay in the note's width; a long press shows a button enlarged.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func toolbarButton(_ title: String, systemImage: String, isActive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .frame(width: 34, height: 32)
            .background(isActive ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 7))
            .help(title)
            .accessibilityShowsLargeContentViewer()
    }

    private var pageField: some View {
        HStack(spacing: 4) {
            TextField("Page", text: $pageText)
                .focused($isEditingPageNumber)
                #if canImport(UIKit)
                .keyboardType(.numberPad)
                #endif
                .multilineTextAlignment(.center)
                .font(.callout.monospacedDigit())
                .frame(width: 44)
                .textFieldStyle(.roundedBorder)
                .onSubmit(goToTypedPage)
                .onChange(of: isEditingPageNumber) { _, isEditing in
                    if isEditing {
                        pageTextWhenEditingBegan = pageText
                    } else {
                        finishEditingPageNumber()
                    }
                }
                .accessibilityLabel("Page number")
            Text("of \(session?.pageCount ?? 0)").font(.callout.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
        }
        .padding(.leading, 4)
    }

    // MARK: Content

    @ViewBuilder private var statusBanner: some View {
        if let session, session.hasExternalConflict {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(conflictBannerText(for: session)).font(.caption)
                Spacer()
                Button("Save a Copy") { saveCopy(of: session) }.font(.caption)
                Button("Use Other Version") { showsReloadConfirmation = true }.font(.caption)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.orange.opacity(0.12))
        } else if let errorMessage = session?.errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.circle")
                .font(.caption).foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.red.opacity(0.08))
        } else if let protection = session?.protection {
            Label(Self.protectionBannerText(for: protection), systemImage: Self.protectionBannerSymbolName(for: protection))
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.quaternary.opacity(0.5))
        }
    }

    /// A signature, unlike a password, can be given up; the PDF view asks before it is.
    private static func protectionBannerText(for protection: PDFProtection) -> String {
        switch protection {
        case .passwordProtected: "This PDF is protected by a password, so Graphite shows it without changing it: annotating is off."
        case .digitallySigned:
            "This PDF is digitally signed, so Graphite shows it without changing it: annotating is off. To edit it anyway, open it in the PDF view."
        }
    }

    static func protectionBannerSymbolName(for protection: PDFProtection) -> String {
        switch protection {
        case .passwordProtected: "lock.fill"
        case .digitallySigned: "signature"
        }
    }

    private func conflictBannerText(for session: PDFSession) -> String {
        switch conflictNotice {
        case .savedCopy(let fileName, let changeVersion) where changeVersion == session.changeVersion:
            "Your annotations were saved as “\(fileName)”."
        case .resolveBeforeOpeningPane:
            "Save a copy or use the other version before opening this PDF in the PDF view."
        case .savedCopy, nil:
            "This PDF changed in another app. Your annotations are still here."
        }
    }

    /// A protected PDF is shown without changes, and a conflict must be resolved first.
    private var canStartAnnotating: Bool {
        guard let session else { return false }
        return !session.hasExternalConflict && !session.isProtected
    }

    private func annotationInput(for session: PDFSession) -> PDFAnnotationInput {
        let isEnabled = isAnnotating && !session.isProtected
        #if canImport(UIKit)
        // The palette gives way to the fixed bar, and to the bar that arranges a picture.
        return PDFAnnotationInput(isEnabled: isEnabled, drawsWithFinger: drawsWithFinger,
                                  showsToolPicker: isEnabled && !usesFixedToolbar && session.selectedPicture == nil && session.textBoxActivity == .idle,
                                  drawsShapes: drawsShapes,
                                  isFocused: isEnabled, fixedTool: usesFixedToolbar ? toolbox.selection : nil,
                                  writingGuides: PDFAnnotationPreferenceKey.writingGuides(pattern: writingGuidePattern, spacing: writingGuideSpacing),
                                  markupStyle: markupStyle)
        #else
        return PDFAnnotationInput(isEnabled: isEnabled, drawsWithFinger: drawsWithFinger, showsToolPicker: false, drawsShapes: drawsShapes)
        #endif
    }

    @ViewBuilder private var content: some View {
        if let session {
            HStack(spacing: 0) {
                if showsThumbnails {
                    thumbnailStrip(for: session)
                        .frame(width: Self.thumbnailSize.width + 24)
                        .transition(GraphiteMotion.slide(from: .leading))
                    Divider()
                }
                // A refreshed or recovered session opens where its viewer was; a new one at
                // the start page, which loading made current.
                GraphitePDFView(session: session,
                                input: annotationInput(for: session),
                                isEmbedded: true,
                                initialPageIndex: { session.currentPageIndex },
                                noteDestination: noteDestination)
                    // A reloaded file is a new session; its view and canvases start fresh.
                    .id(ObjectIdentifier(session))
                    .modifier(EmbeddedPDFPageFit(pageSize: height == nil ? EmbeddedPDFPageFit.shownSize(of: session.document, pageNumber: startPageNumber) : nil))
            }
        } else if let loadingError {
            ContentUnavailableView {
                Label("Cannot Show PDF", systemImage: "doc.questionmark")
            } description: {
                Text(loadingError)
            } actions: {
                Button("Try Again") { self.loadingError = nil; loadGeneration += 1 }
            }
            .frame(height: height == nil ? EmbeddedPDFPageFit.pageAreaHeightWhileLoading : nil)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(height: height == nil ? EmbeddedPDFPageFit.pageAreaHeightWhileLoading : nil)
        }
    }

    private func thumbnailStrip(for session: PDFSession) -> some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    let pageListVersion = session.pageListVersion
                    let placeholderSize = session.document.page(at: 0)?.thumbnailSize(fitting: Self.thumbnailSize) ?? Self.thumbnailSize
                    // Only the rows on screen ask PDFKit for their page.
                    ForEach(PDFThumbnailListPage.rowIndices(of: session.document), id: \.self) { pageIndex in
                        PDFThumbnailListRow(document: session.document, pageIndex: pageIndex, pageListVersion: pageListVersion) { page in
                            thumbnailButton(for: PDFThumbnailListPage(pageIndex: pageIndex, page: page), in: session)
                        } placeholder: {
                            VStack(spacing: 3) {
                                Color.clear.frame(width: placeholderSize.width, height: placeholderSize.height)
                                Text("\(pageIndex + 1)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            .padding(4)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            .background { PDFCurrentPageFollower(session: session, scrollProxy: scrollProxy) }
        }
    }

    private func thumbnailButton(for listPage: PDFThumbnailListPage, in session: PDFSession) -> some View {
        Button {
            session.go(to: listPage.pageIndex)
        } label: {
            EmbeddedPDFThumbnailLabel(session: session, listPage: listPage, renderer: thumbnailRenderer, size: Self.thumbnailSize)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Page \(listPage.pageIndex + 1)")
    }

    // MARK: Actions

    /// Leaving the field without typing keeps the page scrolled to meanwhile.
    private func finishEditingPageNumber() {
        defer { pageTextWhenEditingBegan = nil }
        guard pageText != pageTextWhenEditingBegan else {
            if let session { pageText = "\(session.currentPageIndex + 1)" }
            return
        }
        goToTypedPage()
    }

    private func goToTypedPage() {
        guard let session else { return }
        guard let pageIndex = Self.pageIndex(typed: pageText, pageCount: session.pageCount) else {
            pageText = "\(session.currentPageIndex + 1)"
            return
        }
        session.go(to: pageIndex)
    }

    /// The zero-based page the page field names. It is read as Go to Page reads it, so the
    /// number pad of any script's keyboard works here too.
    static func pageIndex(typed text: String, pageCount: Int) -> Int? {
        PDFPageJumpField.pageNumber(from: text, pageCount: pageCount).map { pageNumber in pageNumber - 1 }
    }

    private func zoom(by factor: CGFloat) {
        guard let pdfView = session?.pdfView else { return }
        pdfView.autoScales = false
        pdfView.scaleFactor = min(max(pdfView.scaleFactor * factor, pdfView.minScaleFactor), pdfView.maxScaleFactor)
    }

    private func openFullPane() {
        guard let session else {
            openInPane(max((startPageNumber ?? 1) - 1, 0))
            return
        }
        // The pane opens its own session from the file, so it must see these edits; with a
        // conflict they cannot be saved, and the banner says what to do first.
        guard !session.hasExternalConflict else {
            conflictNotice = .resolveBeforeOpeningPane
            return
        }
        Task {
            do {
                try await session.saveBeforeClosing()
                stopAnnotating()
                openInPane(session.currentPageIndex)
            } catch {
                session.errorMessage.report(error)
            }
        }
    }

    private func saveCopy(of session: PDFSession) {
        // The copy holds the edits made before it was started; strokes made while it is
        // written are not in it.
        let copiedChangeVersion = session.changeVersion
        Task {
            do {
                let copyLocation = try await session.saveSeparateCopy()
                conflictNotice = .savedCopy(fileName: copyLocation.lastPathComponent, changeVersion: copiedChangeVersion)
            } catch {
                session.errorMessage.report(error)
            }
        }
    }

    private func reload() {
        placeKeptThroughReload = session?.placeToRemember()
        if let session { sessions.remove(session) }
        stopAnnotating()
        session = nil
        conflictNotice = nil
        loadGeneration += 1
    }

    // MARK: Annotating

    private func startAnnotating(_ session: PDFSession) {
        isPreparingToAnnotate = true
        let sessions = sessions
        Task {
            defer { isPreparingToAnnotate = false }
            do {
                let annotatedSession = try await sessions.prepareToAnnotate(session)
                if self.session === session {
                    self.session = annotatedSession
                } else if annotatedSession !== session {
                    sessions.remove(annotatedSession)
                }
                // Released, reloaded, or another embed started annotating meanwhile.
                guard self.session === annotatedSession, sessions.annotatingSession(at: location) == ObjectIdentifier(annotatedSession),
                      !annotatedSession.isProtected else {
                    sessions.endAnnotating(annotatedSession)
                    return
                }
                isAnnotating = true
            } catch {
                session.errorMessage.report(error)
            }
        }
    }

    private func stopAnnotating() {
        isAnnotating = false
        if let session { sessions.endAnnotating(session) }
    }

    // MARK: Loading and releasing

    private func loadIfNeeded() async {
        guard isVisible, session == nil, loadingError == nil else { return }
        let sessions = sessions
        // A session whose closing save failed comes back with its edits and its banner.
        if let keptSession = sessions.takeKeptSession(at: location) {
            sessions.add(keptSession)
            session = keptSession
            pageText = "\(keptSession.currentPageIndex + 1)"
            return
        }
        do {
            let openedSession = try await sessions.openSession(at: location)
            guard !Task.isCancelled, isVisible, session == nil else { return }
            let keptPlace = Self.place(keptThroughReload: placeKeptThroughReload, pageCount: openedSession.pageCount)
            placeKeptThroughReload = nil
            let initialPage = keptPlace?.pageIndex
                ?? startPageNumber.map { pageNumber in min(max(0, pageNumber - 1), max(0, openedSession.pageCount - 1)) } ?? 0
            openedSession.currentPageIndex = initialPage
            openedSession.keptPlace = keptPlace
            sessions.add(openedSession)
            session = openedSession
            pageText = "\(initialPage + 1)"
        } catch {
            guard !Task.isCancelled else { return }
            loadingError = error.localizedDescription
        }
    }

    /// Saves and releases the document once the embed has stayed out of view. The task
    /// keeps the session alive until its edits are written, even if this view is gone.
    private func scheduleRelease() {
        isVisible = false
        stopAnnotating()
        guard let closingSession = session else { return }
        Task {
            try? await Task.sleep(for: Self.releaseDelay)
            guard !isVisible else { return }
            await saveAndRelease(closingSession)
        }
    }

    /// The place a reload keeps, while the new version still has its page; a version with
    /// fewer pages opens at the start page instead.
    static func place(keptThroughReload keptPlace: PDFPagePlace?, pageCount: Int) -> PDFPagePlace? {
        guard let keptPlace, keptPlace.pageIndex >= 0, keptPlace.pageIndex < pageCount else { return nil }
        return keptPlace
    }

    /// The place in the note now names another PDF: the one shown is saved and released at once, and the
    /// new one loads, as when the embed is first shown.
    private func showAnotherPDF() {
        placeKeptThroughReload = nil
        stopAnnotating()
        conflictNotice = nil
        loadingError = nil
        pageText = ""
        guard let closingSession = session else {
            loadGeneration += 1
            return
        }
        session = nil
        loadGeneration += 1
        Task { await saveAndRelease(closingSession) }
    }

    private func saveAndRelease(_ closingSession: PDFSession) async {
        let sessions = sessions
        do {
            try await closingSession.saveBeforeClosing()
        } catch {
            closingSession.errorMessage.report(error)
            // Shown again meanwhile: the banner offers a copy or reload.
            if isVisible, session === closingSession { return }
            // The note may be gone with this view. The session and its edits are kept
            // until an embed of this PDF shows them again, with the banner.
            if session === closingSession { session = nil }
            sessions.remove(closingSession)
            sessions.keep(closingSession)
            return
        }
        if session === closingSession {
            guard !isVisible else { return }
            session = nil
        }
        sessions.remove(closingSession)
    }

    // MARK: Background time

    /// Asks iOS for time to finish a save after the app leaves the screen, so a long PDF
    /// write is not suspended halfway and the app ended with the edits unsaved.
    @MainActor private static func withBackgroundTime(_ operation: () async throws -> Void) async throws {
        #if canImport(UIKit)
        let backgroundTime = PDFSaveBackgroundTime()
        defer { backgroundTime.end() }
        #endif
        try await operation()
    }
}

#if canImport(UIKit)
/// A request for background execution time that ends once, when the save finishes or when
/// iOS says the time is up.
@MainActor
private final class PDFSaveBackgroundTime {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    init() {
        identifier = UIApplication.shared.beginBackgroundTask(withName: "Save PDF annotations") { [weak self] in
            self?.end()
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
#endif

extension EnvironmentValues {
    /// The window's registry of embedded PDFs, set by its root view; nil outside a window.
    @Entry var embeddedPDFSessions: EmbeddedPDFSessions? = nil
}

/// The PDF sessions of the embeds in one window's notes, by file.
///
/// Embeds are created by separate notes and reading views that share no owner, so the
/// window's workspace owns this registry and its views read it from the environment
/// (`embeddedPDFSessions`). It keeps two embeds of one PDF from editing it from separate
/// copies, and it keeps a session whose closing save failed, with its unsaved edits, until
/// an embed of that PDF shows it again. Another window has a registry of its own: a PDF
/// annotated there reaches this window as a change on disk, reloaded when it has no edits
/// here (decided 2026-10-21).
@MainActor @Observable
final class EmbeddedPDFSessions {
    private struct ShownSession {
        weak var session: PDFSession?
    }

    /// How sessions of one vault's PDFs save. The writer coordinates with the vault's
    /// file presenter, so the embeds' own saves do not come back as external changes;
    /// `didSave` tells the workspace instead, which refreshes the index and open tabs.
    struct VaultSaving {
        let writer: AtomicFileWriter
        let didSave: @MainActor (URL) -> Void
    }

    /// Embeds are drawn by reading views and Live Preview widgets that have no workspace
    /// to ask, so the window's workspace registers its open vault here, by root folder.
    @ObservationIgnored private var vaultSaving: (rootPath: String, saving: VaultSaving)?
    @ObservationIgnored private var shownSessionsByLocation: [URL: [ShownSession]] = [:]
    @ObservationIgnored private var keptSessionsByLocation: [URL: [PDFSession]] = [:]
    /// The session of the one embed annotating each PDF.
    private var annotatingSessionsByLocation: [URL: ObjectIdentifier] = [:]

    private static func key(for location: URL) -> URL { location.standardizedFileURL }

    /// Makes PDFs inside `root` save through `saving`, replacing the vault registered
    /// before, as when the window switches vaults.
    func useVault(root: URL, saving: VaultSaving) {
        vaultSaving = (WorkspaceModel.comparablePath(of: root), saving)
    }

    /// Opens a PDF for an embed, saving through its vault's writer when a workspace has
    /// that vault open.
    func openSession(at location: URL) async throws -> PDFSession {
        let saving = vaultSaving(containing: location)
        let session = try await PDFSession.open(location, writer: saving?.writer ?? AtomicFileWriter())
        session.didSave = saving?.didSave
        return session
    }

    private func vaultSaving(containing location: URL) -> VaultSaving? {
        guard let vaultSaving, WorkspaceModel.comparablePath(of: location).hasPrefix(vaultSaving.rootPath + "/") else { return nil }
        return vaultSaving.saving
    }

    /// Counts a view showing `session`: once for each, as one PDF can show on both sides of a split and stays shown
    /// while one of them goes.
    func add(_ session: PDFSession) {
        let key = Self.key(for: session.location)
        shownSessionsByLocation[key] = shownSessionsByLocation[key, default: []].filter { shownSession in shownSession.session != nil }
            + [ShownSession(session: session)]
    }

    /// One view showing `session` went; it stops annotating once no view shows it.
    func remove(_ session: PDFSession) {
        let key = Self.key(for: session.location)
        var shownSessions = shownSessionsByLocation[key, default: []].filter { shownSession in shownSession.session != nil }
        if let index = shownSessions.firstIndex(where: { shownSession in shownSession.session === session }) { shownSessions.remove(at: index) }
        shownSessionsByLocation[key] = shownSessions.isEmpty ? nil : shownSessions
        if !shownSessions.contains(where: { shownSession in shownSession.session === session }) { endAnnotating(session) }
    }

    func otherSessions(showing location: URL, besides session: PDFSession) -> [PDFSession] {
        var others: [PDFSession] = []
        for shownSession in shownSessionsByLocation[Self.key(for: location), default: []].compactMap(\.session)
        where shownSession !== session && !others.contains(where: { other in other === shownSession }) {
            others.append(shownSession)
        }
        return others
    }

    func annotatingSession(at location: URL) -> ObjectIdentifier? {
        annotatingSessionsByLocation[Self.key(for: location)]
    }

    /// Other embeds of the PDF stop annotating when they see this change.
    func beginAnnotating(_ session: PDFSession) {
        annotatingSessionsByLocation[Self.key(for: session.location)] = ObjectIdentifier(session)
    }

    func endAnnotating(_ session: PDFSession) {
        let key = Self.key(for: session.location)
        if annotatingSessionsByLocation[key] == ObjectIdentifier(session) { annotatingSessionsByLocation[key] = nil }
    }

    /// Makes `session` the one that annotates its PDF, and returns the session to annotate.
    ///
    /// Separate copies of one PDF would each refuse the other's save as a change made
    /// outside Graphite. So the other embeds of the PDF stop annotating and are saved
    /// first, and a session without edits is replaced by a fresh one, on the same page,
    /// when they (or the PDF view) changed the file since it was read.
    func prepareToAnnotate(_ session: PDFSession) async throws -> PDFSession {
        beginAnnotating(session)
        do {
            for otherSession in otherSessions(showing: session.location, besides: session) {
                try await otherSession.saveBeforeClosing()
            }
            guard !session.hasUnsavedChanges, try await session.hasChangedExternally() else { return session }
            let refreshedSession = try await openSession(at: session.location)
            refreshedSession.currentPageIndex = min(session.currentPageIndex, max(0, refreshedSession.pageCount - 1))
            let isStillClaimed = annotatingSession(at: session.location) == ObjectIdentifier(session)
            remove(session)
            add(refreshedSession)
            if isStillClaimed { beginAnnotating(refreshedSession) }
            return refreshedSession
        } catch {
            endAnnotating(session)
            throw error
        }
    }

    func keep(_ session: PDFSession) {
        keptSessionsByLocation[Self.key(for: session.location), default: []].append(session)
    }

    func takeKeptSession(at location: URL) -> PDFSession? {
        let key = Self.key(for: location)
        guard var keptSessions = keptSessionsByLocation[key], !keptSessions.isEmpty else { return nil }
        let keptSession = keptSessions.removeFirst()
        keptSessionsByLocation[key] = keptSessions.isEmpty ? nil : keptSessions
        return keptSession
    }
}

#if canImport(UIKit)
/// `PDFPictureAdding` for a viewer whose PDF may not be loaded yet.
private struct EmbeddedPDFPictureAdding: ViewModifier {
    let session: PDFSession?
    @Binding var source: PDFPictureSource?

    func body(content: Content) -> some View {
        if let session {
            content.modifier(PDFPictureAdding(session: session, source: $source))
        } else {
            content
        }
    }
}
#endif

/// A page of the embed's thumbnail strip. It reads the page in view and the page's
/// appearance itself, so a page turned or a stroke redraws the rows on screen, not the viewer.
private struct EmbeddedPDFThumbnailLabel: View {
    let session: PDFSession
    let listPage: PDFThumbnailListPage
    let renderer: PDFThumbnailRenderer
    let size: CGSize

    var body: some View {
        let isCurrent = listPage.pageIndex == session.currentPageIndex
        VStack(spacing: 3) {
            PDFPageThumbnail(page: listPage.page, version: session.appearanceVersion(of: listPage.page), renderer: renderer, size: size)
                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            Text("\(listPage.pageIndex + 1)").font(.caption2.monospacedDigit())
                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
        .padding(4)
        .background(isCurrent ? AnyShapeStyle(.tint.opacity(0.14)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6))
    }
}

/// Puts the page in view into the page field, unless the person is typing in it.
private struct PDFPageFieldFollower: View {
    let session: PDFSession
    let isEditing: Bool
    let showPage: (Int) -> Void

    var body: some View {
        Color.clear.onChange(of: session.currentPageIndex) { _, pageIndex in
            if !isEditing { showPage(pageIndex) }
        }
    }
}

/// The phone's bar and its Add Image menu (`EmbeddedPDFPhoneToolbar`).
extension EmbeddedPDFViewer {
    #if canImport(UIKit)
    private var usesPhoneToolbar: Bool { BasePhoneLayout.applies(isPhone: PencilToolbarStyle.isPhone, horizontalSizeClass: horizontalSizeClass) }

    private var phoneToolbar: some View {
        EmbeddedPDFPhoneToolbar(
            isReady: session != nil, showsThumbnails: showsThumbnails,
            toggleThumbnails: { withAnimation(GraphiteMotion.animation(for: .control)) { showsThumbnails.toggle() } },
            pageField: pageField,
            statusText: session.flatMap { session in session.isSaving ? "Saving…" : (session.hasUnsavedChanges ? "Edited" : nil) },
            isAnnotating: isAnnotating,
            canToggleAnnotating: session != nil && !isPreparingToAnnotate && (isAnnotating || canStartAnnotating),
            toggleAnnotating: {
                if isAnnotating { stopAnnotating() } else if let session { startAnnotating(session) }
            },
            imageMenu: addImageMenu,
            zoomOut: { zoom(by: 1 / Self.zoomStep) }, zoomIn: { zoom(by: Self.zoomStep) },
            openInPane: { openFullPane() })
    }

    @ViewBuilder private var addImageMenu: some View {
        if let session, isAnnotating, !session.isProtected {
            Menu {
                PDFAddImageMenuContent(session: session, source: $pictureSource)
            } label: {
                Image(systemName: "photo.badge.plus").frame(minWidth: 44, minHeight: EmbeddedPDFPhoneToolbar<EmptyView, EmptyView>.height)
            }
            .accessibilityLabel("Add Image")
        }
    }
    #endif
}
