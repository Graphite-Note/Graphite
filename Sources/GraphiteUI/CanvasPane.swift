/**
 * File: CanvasPane.swift
 * ----------------------
 * Layer: UI
 * Description: An Obsidian canvas's pane: its cards and connections, the toolbar with Undo, Redo and Write, and its
 *              More commands in the system's overflow menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.32
 * Date: 30/12/2026
 */

import SwiftUI
import ImageIO
import GraphiteCore
import GraphiteIndex

/// A `.canvas` file open in a tab: Obsidian's Canvas, the JSON Canvas format. Read shows
/// the board and follows links; Write selects, moves, resizes, connects, adds and edits,
/// with the same Write toggle, Undo, Redo and automatic saving as notes and PDFs.
struct CanvasPane: View {
    @Bindable var session: CanvasSession
    @Bindable var workspace: WorkspaceModel
    let tabID: UUID
    /// Whether this canvas's side of the split is focused; only then does the window's
    /// toolbar show its buttons.
    let isFocused: Bool
    @State private var renderCache = CanvasCardRenderCache()
    @State private var filePicker: CanvasFilePicker.Kind?
    @State private var showsReloadConfirmation = false
    @Environment(\.keepsToolbarForSideStillLoading) private var keepsToolbarForSideStillLoading
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideBarsEdge) private var sideBarsEdge
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.renameDocument) private var renameDocument
    @Environment(\.usesDocumentControlRow) private var usesDocumentControlRowSetting
    @Environment(\.showsDocumentControlsInTabBar) private var showsDocumentControlsInTabBar
    @Environment(\.isActiveInItsSide) private var isActiveInItsSide

    private var preferences: GraphitePreferences { workspace.preferences }
    private var usesDocumentControlRow: Bool {
        usesDocumentControlRowSetting ?? DocumentToolbarLayout.usesControlRow(detailWidth: nil, horizontalSizeClass: horizontalSizeClass)
    }

    var body: some View {
        VStack(spacing: 0) {
            banner
            if let cardEnvironment = cardEnvironment(keepingBuildsIn: renderCache) { board(cardEnvironment) }
        }
        .makesRoomForWarningStrips([session.hasExternalConflict, session.errorMessage != nil], of: ObjectIdentifier(session))
        #if canImport(UIKit)
        .safeAreaInset(edge: .top, spacing: 0) {
            if usesDocumentControlRow, !showsDocumentControlsInTabBar, isActiveInItsSide {
                DocumentControlRow(isWriting: $session.isWriting, meaning: .arranging) {
                    if session.isWriting { UndoRedoButtons(availability: session.undoAvailability) }
                }
            }
        }
        #endif
        .modifier(DocumentToolbar { if isFocused || keepsToolbarForSideStillLoading { toolbarContent } })
        .confirmationDialog("Replace the unsaved changes to this canvas, in every window, with the version in the file?",
                            isPresented: $showsReloadConfirmation, titleVisibility: .visible) {
            Button("Use Other Version", role: .destructive) { Task { do { try await session.reload() } catch { workspace.errorMessage.report(error) } } }
        }
        .sheet(item: $filePicker) { kind in
            CanvasFilePicker(workspace: workspace, kind: kind) { path in Task { await addFileCard(path) } }
        }
        .modifier(CanvasNameRequestAlert(session: session))
        .onChange(of: session.pictureZoomRequest) { _, path in
            guard let path else { return }
            session.pictureZoomRequest = nil
            zoom(path)
        }
    }

    /// The edges the board itself reaches beyond the safe area, its controls staying inside it: on iPhone Duo the bottom,
    /// under the home indicator, as a PDF's pages. Not over a bar at the bottom, which would hide cards after Zoom to Fit.
    private var boardEdges: Edge.Set {
        let hasBarAtBottom = horizontalSizeClass == .compact && sideBarsEdge == nil
        return PencilToolbarStyle.isPhone && !hasBarAtBottom ? .bottom : []
    }

    /// The edges the board's color reaches beyond the board: the bottom, and the side with the bars. Not the sidebar's side,
    /// whose glass keeps the window's color.
    private var boardColorEdges: Edge.Set {
        switch sideBarsEdge {
        case .leading: [.bottom, .leading]
        case .trailing: [.bottom, .trailing]
        case nil: .bottom
        }
    }

    // MARK: What the cards need

    /// The board, with its zoom controls, the bars of the Write mode and the field of a label typed where it is drawn.
    private func board(_ cardEnvironment: CanvasCardEnvironment) -> some View {
        CanvasBoardHost(session: session, environment: cardEnvironment)
            .ignoresSafeArea(.container, edges: boardEdges)
            .overlay(alignment: .topTrailing) { CanvasZoomControls(session: session).padding(12) }
            // The writing tools slide up from the bottom edge as Write goes on, and back as it goes off.
            .overlay(alignment: .bottom) {
                ZStack {
                    if session.isWriting {
                        CanvasAddBar(session: session, chooseFile: { kind in filePicker = kind }).padding(.bottom, 16)
                            .transition(GraphiteMotion.slide(from: .bottom).combined(with: .opacity))
                    }
                }
                .animation(GraphiteMotion.commandAnimation(for: .control), value: session.isWriting)
            }
            .overlay {
                ZStack {
                    if session.isWriting {
                        CanvasSelectionBarPlacement(session: session,
                                                    shortcuts: { [workspace, session, isFocused] in
                                                        .answered(as: workspace.keyboardShortcuts, pluginCommands: workspace.communityPlugins.commands,
                                                                  isFocusedSide: isFocused,
                                                                  areFilesChosen: !workspace.fileTreeKeyboardSelection.isEmpty,
                                                                  isNameTyped: session.nameRequest != nil)
                                                    },
                                                    open: { path in open(path) })
                            .transition(.opacity)
                    }
                }
                .animation(GraphiteMotion.commandAnimation(for: .control), value: session.isWriting)
            }
            .overlay { CanvasLabelField(session: session) }
            // The board's color also under bars that stand on the side; the board itself ends beside them, so Zoom to Fit
            // puts no card behind them.
            .background { CanvasPalette.board.ignoresSafeArea(.container, edges: boardColorEdges) }
            .background {
                if session.isWriting, isFocused {
                    CanvasFurtherSelectAll(session: session, keyboardShortcuts: workspace.keyboardShortcuts, plugins: workspace.communityPlugins)
                }
            }
    }

    /// What the cards are shown with; not private so a test can compare two of it.
    /// - Parameter renderCache: Keeps the cards' built Markdown.
    func cardEnvironment(keepingBuildsIn renderCache: CanvasCardRenderCache) -> CanvasCardEnvironment? {
        guard let root = workspace.folderAccess?.root, let index = workspace.index else { return nil }
        let canvasPath = session.path
        return CanvasCardEnvironment(
            canvasPath: canvasPath, root: root, index: index, configuration: readingConfiguration, renderCache: renderCache,
            follow: { [workspace, tabID] target, isWiki, source in
                workspace.activateTab(tabID)
                Task { await workspace.follow(target, from: source, isWiki: isWiki) }
            },
            open: { path in open(path) },
            openPDF: { [workspace, tabID] path, pageIndex in
                workspace.activateTab(tabID)
                Task { await workspace.open(path, pdfPageIndex: pageIndex) }
            },
            baseContext: workspace.baseEmbedContext(for: canvasPath, inTab: tabID),
            imageActions: ReadingImageActions(providerIdentity: ObjectIdentifier(workspace), viewImage: { path in zoom(path) }, editDrawing: nil,
                                              tabOpening: workspace.pictureTabOpening(fromTab: tabID), saveToPhotos: workspace.savePictureToPhotos,
                                              naming: workspace.pictureNameActions { path in zoom(path) }),
            pluginHost: workspace.communityPlugins.hostWhilePluginsAreOn,
            pluginsTurnOnOffer: workspace.communityPlugins.turnOnOfferWhilePluginsAreOff, fileMenuActions: { [workspace, tabID] path in
                workspace.listedFileMenuActions(for: path, fromTab: tabID)
            }, tabID: tabID)
    }

    /// How Markdown on cards reads: as in reading view, without the properties, which an
    /// embedded note does not show either.
    private var readingConfiguration: ReadingConfiguration {
        ReadingConfiguration(usesReadableLineLength: false, usesStrictLineBreaks: workspace.vaultSettings.usesStrictLineBreaks,
                             runsFromRightToLeft: workspace.vaultSettings.runsFromRightToLeft,
                             colorsEnabled: preferences.isEnabled(.colors),
                             paletteHexByName: Dictionary(preferences.colorPalette.map { color in (color.name, color.hex) }, uniquingKeysWith: { firstHex, _ in firstHex }),
                             showsProperties: false,
                             textSize: GraphitePreferences.noteTextSize(Double(workspace.appearance.baseFontSize), for: dynamicTypeSize),
                             drawingVersion: workspace.drawingVersion,
                             embeddedFileChangeCounts: workspace.embeddedFileChanges.counts, indexVersion: workspace.indexVersion)
    }

    /// Opens a file a card shows. This canvas's tab is focused first, so the file opens
    /// on this side of the split.
    private func open(_ path: VaultPath) {
        workspace.open(path, fromTab: tabID)
    }

    /// Zooms a card's picture over the canvas, as the pictures in its text cards zoom (`imageActions`).
    private func zoom(_ path: VaultPath) {
        workspace.viewedImageNote = nil
        workspace.viewedImage = path
    }

    private func addFileCard(_ path: VaultPath) async {
        guard let root = workspace.folderAccess?.root, let location = try? path.url(in: root) else { return }
        session.addFileCard(path, size: await CanvasFileCardSize.size(forFileAt: location, path: path))
    }

    // MARK: Banner and toolbar

    @ViewBuilder private var banner: some View {
        if session.hasExternalConflict {
            ExternalChangeBanner(message: "This canvas changed in another window or app. Your changes are still here.",
                                 saveCopy: { Task { await saveCopy() } }, useOtherVersion: { showsReloadConfirmation = true })
                .arrivesAsWarningStrip()
        } else if let errorMessage = session.errorMessage {
            HStack(spacing: 12) {
                Label(errorMessage, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.red)
                Spacer()
                Button("Dismiss") { session.errorMessage = nil }.font(.callout)
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(.red.opacity(0.08))
            .arrivesAsWarningStrip()
        } else if session.file.unreadableNodeCount + session.file.unreadableEdgeCount > 0 {
            Label(Self.unreadableNotice(for: session.file), systemImage: "info.circle")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(.quaternary.opacity(0.4))
        }
    }

    /// What is said of entries Graphite cannot show: they are counted, and kept.
    static func unreadableNotice(for file: CanvasFile) -> String {
        var parts: [String] = []
        if file.unreadableNodeCount > 0 { parts.append(file.unreadableNodeCount == 1 ? "1 card" : "\(file.unreadableNodeCount) cards") }
        if file.unreadableEdgeCount > 0 { parts.append(file.unreadableEdgeCount == 1 ? "1 connection" : "\(file.unreadableEdgeCount) connections") }
        return parts.joined(separator: " and ") + " in this file cannot be shown. Graphite keeps them in the file as they are."
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) { Group {
            #if canImport(UIKit)
            if !usesDocumentControlRow {
                if session.isWriting, sideBarsEdge == nil || session.undoAvailability.hasStep {
                    UndoRedoButtons(availability: session.undoAvailability)
                }
                DocumentModeToggle(isWriting: $session.isWriting, meaning: .arranging)
            }
            #else
            // The Mac's toolbar has no Undo and Redo (`DocumentToolbarLayout.minimumMacDetailWidthForToolbarControls`):
            // Edit › Undo and ⌘Z reach the board's history.
            DocumentModeToggle(isWriting: $session.isWriting, meaning: .arranging)
            #endif
            #if !os(iOS)
            // Made when opened, as the note's and the PDF's (Docs/Snappiness-Mac-todo.md section 5).
            ToolbarMenuMadeOnClick(title: "More", systemImage: "ellipsis") { moreMenuItems }
                .help("More")
            #endif
        }.tint(.primary) }
        #if os(iOS)
        // The system's overflow menu (•••) holds the More commands together with whatever the
        // bar has no room for, so there is one such menu, also on iPhone Duo's side bar.
        // Its icons take the tint of the items themselves: the column's accent, faint on the menu's
        // material in the dark, reached them past the bar's own (HUNT-280).
        MoreToolbarMenu { moreMenuItems.tint(.primary) }
        #endif
    }

    @ViewBuilder private var moreMenuItems: some View {
        Button("Zoom to Fit", systemImage: "arrow.up.left.and.arrow.down.right") { session.zoomToFit() }
        Button("Actual Size", systemImage: "1.magnifyingglass") { session.resetZoom() }
        if let renameDocument { Button("Rename…", systemImage: "pencil") { renameDocument.rename() } }
        if session.isWriting {
            Divider()
            Button("Select All", systemImage: "checkmark.circle") { session.selectAll() }
                .keyboardShortcut(workspace.keyboardShortcuts.menuShortcut(for: .canvasSelectAll))
            Toggle("Snap to Grid", systemImage: "grid", isOn: $session.snapsToGrid)
            Toggle("Snap to Objects", systemImage: "rectangle.split.2x1", isOn: $session.snapsToObjects)
        }
        Divider()
        Button("Save Now", systemImage: "square.and.arrow.down") { Task { try? await session.save() } }
        FileLocationMenuItems(path: session.path, openingLink: workspace.openingLink(to: session.path), vaultRoot: workspace.folderAccess?.root)
        if preferences.isEnabled(.bookmarks) {
            let isBookmarked = workspace.bookmarks.fileBookmark(for: session.path) != nil
            Button(VaultEntryAction.bookmarkTitle(isBookmarked: isBookmarked), systemImage: isBookmarked ? "bookmark.slash" : "bookmark") {
                Task { await workspace.toggleBookmark(session.path) }
            }
        }
        WorkspaceMoreMenuItems()
    }

    private func saveCopy() async {
        do {
            let path = try await session.saveSeparateCopy()
            await workspace.open(path)
            await workspace.showInListings(path)
        } catch { workspace.errorMessage.report(error) }
    }
}

/// The size a new file card gets: a picture's follows its shape, a PDF's a page's.
enum CanvasFileCardSize {
    private static let pictureWidth: CGFloat = 400
    private static let pictureHeightRange: ClosedRange<CGFloat> = 80...1200

    static func size(forFileAt location: URL, path: VaultPath) async -> CGSize {
        let fileExtension = path.fileExtension
        if DocumentKind.audioFileExtensions.contains(fileExtension) { return CGSize(width: 400, height: 120) }
        if DocumentKind.videoFileExtensions.contains(fileExtension) { return CanvasSession.NewCardSize.media }
        switch DocumentKind(path: path) {
        case .image:
            let pixelSize = await Task.detached(priority: .userInitiated) { imagePixelSize(at: location) }.value
            guard let pixelSize, pixelSize.width > 0, pixelSize.height > 0 else { return CanvasSession.NewCardSize.media }
            let height = (pictureWidth * pixelSize.height / pixelSize.width).rounded()
            return CGSize(width: pictureWidth, height: min(max(height, pictureHeightRange.lowerBound), pictureHeightRange.upperBound))
        case .pdf:
            return CGSize(width: 400, height: 520)
        default:
            return CanvasSession.NewCardSize.note
        }
    }

    /// The picture's size from its header, without decoding it.
    private nonisolated static func imagePixelSize(at location: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(location as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat, let height = properties[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        // A photo stored sideways is shown upright.
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }
}

// MARK: Controls on the board

/// Zoom in, zoom out and "Zoom to fit", at the board's top-right corner as in Obsidian.
private struct CanvasZoomControls: View {
    let session: CanvasSession
    private static let zoomStep: CGFloat = 1.4

    var body: some View {
        VStack(spacing: 0) {
            Button("Zoom In", systemImage: "plus.magnifyingglass") { session.zoom(by: Self.zoomStep) }
                .help("Zoom In")
                .disabled(session.viewport.scale >= CanvasViewport.maximumScale)
            Divider().frame(width: 28)
            Button("Zoom Out", systemImage: "minus.magnifyingglass") { session.zoom(by: 1 / Self.zoomStep) }
                .help("Zoom Out")
                .disabled(session.viewport.scale <= CanvasViewport.minimumScale)
            Divider().frame(width: 28)
            Button("Zoom to Fit", systemImage: "arrow.up.left.and.arrow.down.right") { session.zoomToFit() }
                .help("Zoom to Fit")
                .accessibilityIdentifier("canvasZoomToFit")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(CanvasBarButtonStyle())
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: GraphiteChrome.menuCornerRadius))
        .overlay { RoundedRectangle(cornerRadius: GraphiteChrome.menuCornerRadius).strokeBorder(.separator) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Zoom")
        .accessibilityValue("\(Int((session.viewport.scale * 100).rounded())) percent")
    }
}

/// A square button of the board's floating bars, large enough for a finger.
private struct CanvasBarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body)
            .frame(minWidth: GraphiteChrome.minimumTarget, minHeight: GraphiteChrome.minimumTarget)
            .contentShape(Rectangle())
            .pointerHoverHighlight(in: RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous))
            .foregroundStyle(isEnabled ? .primary : .tertiary)
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// The cards that can be added, at the bottom of the board while writing, as in Obsidian.
private struct CanvasAddBar: View {
    let session: CanvasSession
    let chooseFile: (CanvasFilePicker.Kind) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button("Add Text Card", systemImage: "note.text.badge.plus") { session.addTextCard() }
                .help("Add Text Card")
                .accessibilityIdentifier("canvasAddText")
            Button("Add Note from Vault", systemImage: "doc.text") { chooseFile(.note) }
                .help("Add Note from Vault")
            Button("Add Media from Vault", systemImage: "photo") { chooseFile(.media) }
                .help("Add Media from Vault")
            Button("Add Web Link", systemImage: "globe") { session.endEditing(); session.nameRequest = .webAddress }
                .help("Add Web Link")
            Button("Add Group", systemImage: "rectangle.dashed") { session.addGroup() }
                .help("Add Group")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(CanvasBarButtonStyle())
        .padding(.horizontal, 6)
        .background(.regularMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(.separator) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Add to canvas")
    }
}

/// Answers the vault's shortcuts of Select All, which the closed More menu does not; on the Mac ⌘A is the Edit menu's. Not
/// while a card's text, a group's name or a label is typed: ⌥L, say, types a character there. A view of its own, as a card's text changes with each key.
struct CanvasFurtherSelectAll: View {
    let session: CanvasSession
    let keyboardShortcuts: VaultKeyboardShortcuts
    let plugins: CommunityPluginHost

    var body: some View {
        FurtherShortcutButtons(title: "Select All", combinations: combinations) { session.selectAll() }
    }

    var combinations: [KeyCombination] {
        guard session.isWriting, session.textEdit == nil, session.nameRequest == nil else { return [] }
        return keyboardShortcuts.furtherCanvasShortcuts(for: .canvasSelectAll, pluginCommands: plugins.commands)
    }
}

/// Puts the selection's bar just above the selection, or below it near the top of the
/// board, and keeps it on screen when the selection is not.
private struct CanvasSelectionBarPlacement: View {
    let session: CanvasSession
    /// Asked as the bar is drawn, so the board is not drawn again for each file chosen in the tree.
    let shortcuts: () -> CanvasSelectionShortcuts
    let open: (VaultPath) -> Void
    @State private var barSize = CGSize(width: 240, height: 48)
    private static let gap: CGFloat = 40

    var body: some View {
        // Hidden during a drag, which would drag the bar along under the finger.
        let isDragging = !session.previewFrames.isEmpty || session.selectionRectangle != nil || session.pendingConnection != nil
        if session.hasSelection, !isDragging, let selectionBounds = session.selectionBounds {
            GeometryReader { geometry in
                let selectionFrame = session.viewport.viewFrame(forBoardFrame: selectionBounds)
                let halfWidth = barSize.width / 2, halfHeight = barSize.height / 2
                let fitsAbove = selectionFrame.minY - Self.gap - halfHeight >= halfHeight + 8
                let centerY = fitsAbove ? selectionFrame.minY - Self.gap : selectionFrame.maxY + Self.gap
                CanvasSelectionBar(session: session, shortcuts: shortcuts(), open: open)
                    .onGeometryChange(for: CGSize.self) { barGeometry in barGeometry.size } action: { size in barSize = size }
                    .position(x: min(max(selectionFrame.midX, halfWidth + 8), max(geometry.size.width - halfWidth - 8, halfWidth + 8)),
                              y: min(max(centerY, halfHeight + 8), max(geometry.size.height - halfHeight - 80, halfHeight + 8)))
            }
        }
    }
}

/// The vault's shortcuts for the selection bar's actions.
struct CanvasSelectionShortcuts: Equatable {
    var deleteSelection: KeyboardShortcut?
    var duplicateSelection: KeyboardShortcut?
    /// The vault's other shortcuts of the two, which buttons of their own answer (`FurtherShortcutButtons`).
    var furtherDeleteSelection: [KeyCombination] = []
    var furtherDuplicateSelection: [KeyCombination] = []

    /// The bar's buttons answer their keys wherever the keyboard is in the window, and before the menu bar: they have none
    /// while the other side of the split is focused, while files chosen in the tree or the library take ⌘D and ⌘⌫, or
    /// while a group's name or a connection's label is typed on the board.
    @MainActor static func answered(as keyboardShortcuts: VaultKeyboardShortcuts, pluginCommands: [CommunityPluginCommand] = [],
                                    isFocusedSide: Bool, areFilesChosen: Bool, isNameTyped: Bool) -> CanvasSelectionShortcuts {
        guard isFocusedSide, !areFilesChosen, !isNameTyped else { return CanvasSelectionShortcuts() }
        return CanvasSelectionShortcuts(
            deleteSelection: keyboardShortcuts.menuShortcut(for: .canvasDeleteSelection),
            duplicateSelection: keyboardShortcuts.menuShortcut(for: .canvasDuplicateSelection),
            furtherDeleteSelection: keyboardShortcuts.furtherCanvasShortcuts(for: .canvasDeleteSelection, pluginCommands: pluginCommands),
            furtherDuplicateSelection: keyboardShortcuts.furtherCanvasShortcuts(for: .canvasDuplicateSelection, pluginCommands: pluginCommands))
    }
}

/// What can be done with the selected cards and connections.
private struct CanvasSelectionBar: View {
    let session: CanvasSession
    let shortcuts: CanvasSelectionShortcuts
    let open: (VaultPath) -> Void
    @State private var showsColors = false

    var body: some View {
        let nodes = session.selectedNodes, edges = session.selectedEdges
        let onlyNode = nodes.count == 1 && edges.isEmpty ? nodes.first : nil
        let onlyEdge = edges.count == 1 && nodes.isEmpty ? edges.first : nil
        HStack(spacing: 0) {
            if session.textEdit != nil {
                Button("Done") { session.endEditing() }
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 10)
                    .accessibilityIdentifier("canvasDoneEditing")
            } else {
                Button("Delete", systemImage: "trash") { session.deleteSelection() }
                    .help("Delete").keyboardShortcut(shortcuts.deleteSelection)
                    .accessibilityIdentifier("canvasDelete")
                    .background { furtherShortcutButtons(offersDuplicate: !nodes.isEmpty) }
                Button("Color", systemImage: "paintpalette") { showsColors = true }
                    .help("Color")
                    .popover(isPresented: $showsColors) {
                        CanvasColorChooser(currentColor: Self.sharedColor(of: nodes, edges)) { color in
                            session.setColorOfSelection(color)
                            showsColors = false
                        }
                    }
                Button("Zoom to Selection", systemImage: "arrow.up.left.and.arrow.down.right") { session.zoomToSelection() }.help("Zoom to Selection")
                if let onlyNode {
                    switch onlyNode.content {
                    case .text: Button("Edit Text", systemImage: "pencil") { session.beginEditingText(of: onlyNode.id) }.help("Edit Text")
                    case .group:
                        Button("Rename Group", systemImage: "pencil") { session.nameRequest = .groupLabel(nodeIdentifier: onlyNode.id) }.help("Rename Group")
                    case .file(let path, _):
                        if let picture = session.pictureOfImageCard(withIdentifier: onlyNode.id) {
                            Button("Zoom In", systemImage: PictureCommand.zoomIn.systemImage) { session.pictureZoomRequest = picture }.help("Zoom In")
                        }
                        if let vaultPath = try? VaultPath(path) {
                            Button("Open File", systemImage: "arrow.up.forward.square") { open(vaultPath) }.help("Open File")
                        }
                    case .link, .unknown: EmptyView()
                    }
                }
                if let onlyEdge {
                    Button("Edit Label", systemImage: "character.cursor.ibeam") { session.nameRequest = .edgeLabel(edgeIdentifier: onlyEdge.id) }
                        .help("Edit Label")
                }
                if !edges.isEmpty && nodes.isEmpty { lineEndsMenu(for: edges) }
                if !nodes.isEmpty {
                    Button("Duplicate", systemImage: "plus.square.on.square") { session.duplicateSelection() }
                        .help("Duplicate").keyboardShortcut(shortcuts.duplicateSelection)
                    Menu("Arrange", systemImage: "square.3.layers.3d") {
                        Button("Bring to Front", systemImage: "square.3.layers.3d.top.filled") { session.bringSelectionToFront() }
                        Button("Send to Back", systemImage: "square.3.layers.3d.bottom.filled") { session.sendSelectionToBack() }
                        Divider()
                        Button("Group Selection", systemImage: "rectangle.dashed") { session.addGroup() }
                    }
                    .help("Arrange")
                }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(CanvasBarButtonStyle())
        .menuStyle(.button)
        .padding(.horizontal, 6)
        .background(.regularMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(.separator) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Selection")
    }

    /// The vault's further shortcuts of Delete and, with a card selected, of Duplicate.
    @ViewBuilder private func furtherShortcutButtons(offersDuplicate: Bool) -> some View {
        FurtherShortcutButtons(title: "Delete", combinations: shortcuts.furtherDeleteSelection) { session.deleteSelection() }
        if offersDuplicate {
            FurtherShortcutButtons(title: "Duplicate", combinations: shortcuts.furtherDuplicateSelection) { session.duplicateSelection() }
        }
    }

    /// The color every selected card and connection has, when they all have the same.
    private static func sharedColor(of nodes: [CanvasNode], _ edges: [CanvasEdge]) -> CanvasColor? {
        let colors = Set(nodes.map(\.color) + edges.map(\.color))
        return colors.count == 1 ? colors.first ?? nil : nil
    }

    /// Where a connection has arrows, named in words, with the current choice checked.
    private func lineEndsMenu(for edges: [CanvasEdge]) -> some View {
        let choices: [(title: String, fromEnd: CanvasEdgeEnd, toEnd: CanvasEdgeEnd)] = [
            ("Arrow at the End", .none, .arrow), ("Arrow at the Start", .arrow, .none), ("Arrows at Both Ends", .arrow, .arrow), ("No Arrows", .none, .none),
        ]
        return Menu("Line Ends", systemImage: "arrow.left.and.right") {
            ForEach(choices, id: \.title) { choice in
                let isCurrent = edges.allSatisfy { edge in edge.fromEnd == choice.fromEnd && edge.toEnd == choice.toEnd }
                Button { session.setEndsOfSelectedEdges(fromEnd: choice.fromEnd, toEnd: choice.toEnd) } label: {
                    if isCurrent { Label(choice.title, systemImage: "checkmark") } else { Text(choice.title) }
                }
            }
        }
    }
}

// MARK: Names and files

/// Asks for a new link card's web address in a small alert; a group's name and a connection's label are typed on the
/// board (`CanvasLabelField`).
private struct CanvasNameRequestAlert: ViewModifier {
    let session: CanvasSession
    @State private var text = ""

    func body(content: Content) -> some View {
        content
            .alert("Add Web Link", isPresented: Binding(get: { session.nameRequest == .webAddress }, set: { isPresented in
                if !isPresented, session.nameRequest == .webAddress { session.nameRequest = nil }
            })) {
                TextField("https://…", text: $text)
                    #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .autocorrectionDisabled()
                Button("Add") { session.addLinkCard(address: text) }
                Button("Cancel", role: .cancel) {}
            }
            .onChange(of: session.nameRequest) { _, newRequest in
                if newRequest == .webAddress { text = "" }
            }
    }
}

/// Chooses a file of the vault for a new card: a note, or a picture, PDF, recording or
/// video. Recent files are listed until something is typed.
struct CanvasFilePicker: View {
    enum Kind: String, Identifiable {
        case note, media
        var id: String { rawValue }

        func includes(_ path: VaultPath) -> Bool {
            switch DocumentKind(path: path) {
            case .markdown: self == .note
            case .image, .pdf, .media: self == .media
            case .base, .canvas, .other: false
            }
        }

        /// The only files the index ranks, so files of the other kind that match the words better cannot push these out of
        /// the limit.
        private var searchedFileExtensions: Set<String> {
            switch self {
            case .note: ["md", "markdown"]
            case .media: DocumentKind.imageFileExtensions.union(DocumentKind.audioFileExtensions).union(DocumentKind.videoFileExtensions).union(["pdf"])
            }
        }

        private static let matchLimit = 200

        /// The files of this kind whose name matches what was typed, best first.
        func files(matching query: String, in index: VaultIndex) async throws -> [VaultPath] {
            let matches = try await index.quickSwitcherMatches(for: query, limit: Self.matchLimit, onlyFileExtensions: searchedFileExtensions,
                                                               alsoMatchesAliases: self == .note)
            var seenPaths: Set<VaultPath> = []
            return matches.map(\.path).filter { path in includes(path) && seenPaths.insert(path).inserted }
        }
    }

    @Bindable var workspace: WorkspaceModel
    let kind: Kind
    let choose: (VaultPath) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var search = CanvasFileSearch()
    private static let recentFileCount = 30

    /// What the list answers. The index is part of it, so words typed while the vault still opens are looked for when it is there.
    private struct SearchRequest: Equatable {
        let words: String
        let hasIndex: Bool
    }

    var body: some View {
        NavigationStack {
            List(search.paths) { path in
                Button {
                    choose(path)
                    dismiss()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(workspace.preferences.displayName(for: path))
                            if !path.parent.rawValue.isEmpty { Text(path.parent.rawValue).font(.caption).foregroundStyle(.secondary) }
                        }
                    } icon: { Image(systemName: DocumentKind(path: path).systemImage) }
                }
            }
            .overlay {
                if let missingWords = search.wordsWithoutAnyFile {
                    ContentUnavailableView.search(text: missingWords)
                } else if search.paths.isEmpty {
                    ContentUnavailableView(kind == .note ? "Find a Note" : "Find a File", systemImage: "magnifyingglass", description: Text("Type part of its name."))
                }
            }
            .searchable(text: $query, prompt: kind == .note ? "Find a note" : "Find a picture, PDF, recording, or video")
            .navigationTitle(kind == .note ? "Add Note from Vault" : "Add Media from Vault")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: SearchRequest(words: query.trimmingCharacters(in: .whitespaces), hasIndex: workspace.index != nil)) {
                let words = query.trimmingCharacters(in: .whitespaces)
                guard !words.isEmpty else {
                    search.showRecentFiles(workspace.existingRecentFiles(limit: Self.recentFileCount).filter(kind.includes))
                    return
                }
                guard let index = workspace.index else { return } // Looked for once the vault's index is open.
                do {
                    try await search.look(for: words) { words in try await kind.files(matching: words, in: index) }
                } catch is CancellationError {
                } catch { workspace.errorMessage.report(error) }
            }
        }
        .sheetMinimumSize(width: 340, height: 450)
    }
}
