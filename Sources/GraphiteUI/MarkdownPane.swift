/**
 * File: MarkdownPane.swift
 * ------------------------
 * Layer: UI
 * Description: A note's pane: reading view, Live Preview or source, with its toolbar.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 1.03
 * Date: 23/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteApple

struct MarkdownPane: View {
    @Bindable var session: MarkdownSession
    @Bindable var workspace: WorkspaceModel
    /// The tab the note is open in, which keeps the heading to show.
    @Bindable var document: TabDocument
    let tabID: UUID
    /// Whether this note's side of the split is focused; only then does the window's
    /// toolbar show its buttons.
    let isFocused: Bool
    @Binding var showsLinksInspector: Bool
    /// What the pane holds for the note it shows, replaced whole when it shows another note.
    @State private var noteState = MarkdownPaneNoteState()
    /// What the note's text says about footnotes and callouts, read once for all its rendered blocks.
    @State private var noteSnapshots = NoteReadingSnapshots()
    #if canImport(UIKit)
    /// A view in the pane's window, which Other Color… of the Color menus presents the colour picker from.
    @State private var otherTextColorAnchor = OtherColorPickerAnchor.Holder()
    #endif
    @Environment(\.showTemplatePicker) private var showTemplatePicker
    @Environment(\.showCommandPalette) private var showCommandPalette
    @Environment(\.renameDocument) private var renameDocument
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.usesDocumentControlRow) private var usesDocumentControlRowSetting
    @Environment(\.showsDocumentControlsInTabBar) private var showsDocumentControlsInTabBar
    @Environment(\.isActiveInItsSide) private var isActiveInItsSide
    @Environment(\.windowPaletteCommands) private var windowPaletteCommands
    @Environment(\.noteIcons) private var noteIcons

    init(session: MarkdownSession, workspace: WorkspaceModel, document: TabDocument, tabID: UUID, isFocused: Bool, showsLinksInspector: Binding<Bool>) {
        self.session = session
        self.workspace = workspace
        self.document = document
        self.tabID = tabID
        self.isFocused = isFocused
        _showsLinksInspector = showsLinksInspector
    }

    /// Kept by the session, so commands and the keyboard can switch it too.
    private var viewMode: NoteViewMode {
        get { session.viewMode }
        nonmutating set { session.viewMode = newValue }
    }

    private var preferences: GraphitePreferences { workspace.preferences }
    #if canImport(UIKit)
    /// Asked once: each call reads the device's capabilities and loaded a library on the
    /// way, and the pane asked twice on every update (about 2 ms each in the simulator).
    private static let canTakePhotos = UIImagePickerController.isSourceTypeAvailable(.camera)
    #endif
    /// The chosen note text size, grown with the system text size.
    private var noteTextSize: Double { GraphitePreferences.noteTextSize(Double(workspace.noteBaseFontSize), for: dynamicTypeSize) }
    /// Headings held back on a phone at the accessibility text sizes, while the text keeps growing.
    private var headingGrowth: HeadingGrowth { HeadingGrowth.shown(isPhone: SettingsDevice.current == .phone, dynamicTypeSize: dynamicTypeSize) }
    private var isEditing: Bool { viewMode != .reading }

    /// Live Preview or Source: the note's UIKit or AppKit text view and what floats over it.
    @ViewBuilder private var noteEditor: some View {
        NativeMarkdownEditor(session: session, configuration: editorConfiguration, environment: livePreviewEnvironment,
                             headingScrollRequest: document.headingScrollRequest, actions: editorActionsWithSlashCommands,
                             retention: workspace.markdownEditorRetention, retentionOwner: document,
                             readAloudRange: workspace.readAloud?.highlight(in: session.path),
                             followsReading: workspace.readAloud?.shouldFollow(session.path) ?? false,
                             suspendReadingFollow: { workspace.readAloud?.suspendFollowing(in: session.path.rawValue) },
                             readAloudHooks: readAloudHooks, contextMenu: editorContextMenuActions,
                             keyCommandTable: workspace.keyboardShortcuts.editorKeyCommands) { target, isWiki in
            follow(target, isWiki: isWiki)
        }
        .offeringNoteAdditions(noteAdditions)
        .renamingInTitle(inlineTitleRenaming)
        // The suggestions change at every keystroke; only this overlay reads them.
        .overlay(alignment: .topLeading) { CompletionPopupOverlay(model: session.completion) }
        #if os(iOS)
        // Under the phone's glass bars, as the reading view is: a hidden bottom bar leaves no blank band.
        .runningUnderPhoneBars(isCompactWidth: isCompactWidth)
        #endif
        .onAppear { session.completion.suggest(from: workspace, for: session) }
        // The pane stays when the tab shows another note; its editor does not, so the
        // editor kept for that note (`MarkdownEditorRetention`) comes back.
        .id(ObjectIdentifier(session))
    }

    var body: some View {
        VStack(spacing: 0) {
            banner
            if viewMode == .reading, let root = workspace.folderAccess?.root, let index = workspace.index {
                MarkdownPreview(source: session.text, path: session.path, root: root, index: index, configuration: readingConfiguration,
                                headingScrollRequest: $document.headingScrollRequest,
                                handledScrollToken: Binding(get: { session.handledHeadingScrollToken }, set: { token in session.handledHeadingScrollToken = token }),
                                navigate: { target, isWiki in follow(target, isWiki: isWiki) },
                                openPDF: openPDF,
                                updateProperties: readingViewPropertyUpdate,
                                baseContext: workspace.baseEmbedContext(for: session.path),
                                folding: ReadingFolding(foldedKeys: session.foldedKeys) { [session] key in
                                    if session.foldedKeys.contains(key) { session.foldedKeys.remove(key) } else { session.foldedKeys.insert(key) }
                                },
                                blocksCache: session.readingBlocksCache, savedPosition: session.readingPosition,
                                takeStart: { [session] in session.takeReadingStart() },
                                startsHidden: session.readingStartsAtShownText,
                                toggleTask: { [session] note, location in await workspace.toggleReadingTask(at: location, in: note, shownBy: session) },
                                readingWord: ReadingWordSource { [readAloud = workspace.readAloud, path = session.path] in readAloud?.highlight(in: path) },
                                followsReading: workspace.readAloud?.shouldFollow(session.path) ?? false,
                                suspendReadingFollow: { workspace.readAloud?.suspendFollowing(in: session.path.rawValue) })
                .environment(\.readingImageActions, readingImageActions)
                .environment(\.embeddedFileChanges, workspace.embeddedFileChanges)
                .environment(\.readingNoteLinkOpening, ReadingNoteLinkOpening { target, isWiki, placement in
                    follow(target, isWiki: isWiki, placement: placement)
                })
                .environment(\.readingMediaPlayers, session.mediaPlayers)
                .environment(\.noteBlockViews, session.blockViews)
                .environment(\.communityPluginCodeBlocks, workspace.communityPlugins.hostWhilePluginsAreOn)
                .environment(\.communityPluginsTurnOnOffer, workspace.communityPlugins.turnOnOfferWhilePluginsAreOff)
                .environment(\.readingTagSearch, tagSearch)
                .environment(\.propertySuggestionLookup, preferences.isEnabled(.properties) ? workspace.propertySuggestionLookup(linkingFrom: session.path) : nil)
                .modifier(QuickFontSizePinchModifier(adjustment: quickFontSizeAdjustment))
                .environment(\.lassoNoteDestination, LassoNoteDestination.note(session, in: workspace))
                // Photos, files and sidebar items dropped on the note are added at its end.
                .onDrop(of: LibraryDropReader.acceptedTypes, isTargeted: nil) { [workspace, session] providers in
                    workspace.receiveDrop(providers, intoNote: session)
                }
                // The pane stays when the tab shows another note; its reading view does not.
                .id(ObjectIdentifier(session))
            } else {
                noteEditor
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // A note keeps its three-way view control in the window's bar: the row holds Undo and Redo while the note
            // is written, and is not shown while it is read.
            if usesDocumentControlRow, !showsDocumentControlsInTabBar, isActiveInItsSide, isEditing {
                DocumentControlRow(isWriting: nil) {
                    #if canImport(UIKit)
                    if isEditing { UndoRedoButtons(availability: session.undoAvailability) }
                    #endif
                }
            }
        }
        // The theme's page color behind the note, in both views; Graphite's own without a theme.
        .background { pageBackground }
        // Under the title, as a PDF shows its page there, rather than over the note's text. Not on a phone in a compact
        // width: Back, Add, the three views and ••• leave the title no room, and a clipped count read as broken
        // letters (2026-12-02).
        .modifier(WordCountDisplay(session: session,
                                   isShown: preferences.isEnabled(.wordCount) && isFocused && !(isCompactWidth && PencilToolbarStyle.isPhone),
                                   isCompactWidth: isCompactWidth))
        .toolbar { if isFocused { toolbarContent } }
        #if os(macOS)
        .onChange(of: editorMenuRegistrationKey, initial: true) { _, key in updateEditorMenuRegistration(key) }
        .onDisappear {
            workspace.editorMenus.unregister(tabID: tabID)
            // The note's videos and recordings stop with the note leaving the screen, as each embed's own did.
            session.mediaPlayers.pauseAll()
        }
        #endif
        .sheet(isPresented: $noteState.showsReadingSections, onDismiss: {
            if let pending = noteState.pendingReadingSection {
                noteState.pendingReadingSection = nil
                guard session.text.isExactly(pending.source) else {
                    workspace.errorMessage = "The note changed. Choose the reading section again."
                    return
                }
                startReading(range: pending.section.range, scope: pending.section.title)
            }
        }) {
            ReadAloudSectionPicker(source: session.text) { section, source in
                noteState.pendingReadingSection = (section, source)
            }
        }
        // Folding or unfolding while this note is read changes what is still to be read.
        .onChange(of: session.foldedKeys) { _, _ in workspace.readAloud?.foldsDidChange(in: session.path, hiddenRanges: foldedRanges) }
        .onChange(of: workspace.calloutFolds.expansion(for: session.path.rawValue)) { _, _ in
            workspace.readAloud?.foldsDidChange(in: session.path, hiddenRanges: foldedRanges)
        }
        .environment(\.calloutFoldNote, (workspace.calloutFolds, session.path.rawValue))
        .environment(\.headingGrowth, headingGrowth)
        // In the reading view, "Read from Here" after scrolling starts at the top block shown;
        // also when Read Aloud is turned on while the reading view is shown, and when the
        // pane shows another note.
        .onChange(of: MarkdownPaneNoteState.ReadingWithNavigatorKey(note: ObjectIdentifier(session),
                                                                    isReadingWithNavigator: viewMode == .reading && workspace.readAloudNavigator != nil),
                  initial: true) { _, key in
            if key.isReadingWithNavigator, let navigator = workspace.readAloudNavigator {
                navigator.visibleLocation = { [session] in session.readingPosition.topLocation() }
                // The reading view has no tap to read yet; "Read from Here" is in the player.
                navigator.supportsTapToRead = false
            }
        }
        // The text and the cursor change at every keystroke. Only these small views read
        // them, so typing and moving the cursor do not rebuild the pane and its toolbar.
        .background {
            Group {
                AutosaveDriver(session: session) { noteState.readingStartOffset = nil }
                DrawingAtCursorTracker(session: session, workspace: workspace, noteState: $noteState)
                #if canImport(UIKit)
                OtherColorPickerAnchor(holder: otherTextColorAnchor)
                #endif
            }
            // Made again for another note, so neither carries the last note's state over.
            .id(ObjectIdentifier(session))
        }
        // What this pane kept about the last note goes when the tab shows another one.
        .onChange(of: ObjectIdentifier(session)) { noteState = MarkdownPaneNoteState() }
        // The Properties view reads the types assigned in `.obsidian/types.json`; they are
        // read again as the index takes in changed files.
        .task(id: "\(session.path.rawValue)|\(workspace.indexVersion)") { await session.loadDeclaredPropertyTypes() }
        // A jump to a heading or match inside a folded section unfolds it, in either view.
        .onChange(of: document.headingScrollRequest?.token) {
            if let request = document.headingScrollRequest { session.unfold(toShow: request) }
        }
        .confirmationDialog("Replace your unsaved text with the version saved by the other app?", isPresented: $noteState.showsReloadConfirmation, titleVisibility: .visible) {
            Button("Use Other Version", role: .destructive) { Task { do { try await session.reload() } catch { workspace.errorMessage.report(error) } } }
        }
        .modifier(attachmentImport)
        .sheet(isPresented: $noteState.showsLinkPicker) { workspace.noteLinkPicker(for: session.path) { link in session.insert(link) } }
        .modifier(BaseEmbedPickerPresentation(isPresented: $noteState.showsBaseEmbedPicker,
                                              source: workspace.baseEmbedPickerSource(notePath: session.path), session: session))
        .modifier(NoteIconPickerPresentation(request: $noteState.iconPickerRequest, setIcon: session.setIcon,
                                             choosePicture: noteAdditions?.chooseIconPicture,
                                             saveSticker: { [workspace, path = session.path] sticker, _ in
                                                 Task { await workspace.saveStickerIcon(sticker, forNoteAt: path) }
                                             }) { error in workspace.errorMessage.report(error) })
        .modifier(notebookInsertion)
    }

    /// The pickers of Photos, Files, the camera and the scanner, saving into this note.
    private var attachmentImport: NoteAttachmentImport {
        NoteAttachmentImport(noteState: $noteState,
                             saveAttachment: { [workspace, session] data, stem, fileExtension in
                                 await workspace.saveAttachment(data, stem: stem, fileExtension: fileExtension, into: session)
                             },
                             importFile: { [workspace, session] location in await workspace.importAttachment(from: location, into: session) },
                             saveScan: { [workspace, session] scan, scannedAt in
                                 await workspace.insertScannedDocument(scan, scannedAt: scannedAt, into: session)
                             },
                             reportError: { [workspace] error in workspace.errorMessage.report(error) },
                             reportMessage: { [workspace] message in workspace.errorMessage = message },
                             savePictureRow: SettingsDevice.current != .phone ? nil
                                 : { [workspace, session] pictures in await workspace.savePictureRow(pictures, into: session) })
    }

    /// The New Notebook sheet that Insert › New Notebook asks for.
    private var notebookInsertion: NotebookInsertionPresentation {
        let attachmentFolder = workspace.attachmentDirectoryDescription(for: session.path, settings: workspace.vaultSettings)
        return NotebookInsertionPresentation(document: document, notePath: session.path, attachmentFolderDescription: attachmentFolder,
                                             initialOptions: { [preferences] in preferences.notebookCreation.initialOptions() },
                                             create: { [workspace, session] name, options, placement, request in
                                                 workspace.createNotebook(named: name, options: options, placement: placement,
                                                                          from: session, request: request)
                                             })
    }

    /// The pane shows the tab's next note in place (see `TabDocumentView`); nothing it was
    /// about to do for the last one carries over.
    /// Link and tag suggestions just below the cursor, or above it near the bottom.
    @ViewBuilder private var banner: some View {
        if session.hasExternalConflict {
            ExternalChangeBanner(message: "This note changed in another app. Your edits are still here.",
                                 saveCopy: { Task { await saveCopy() } }, useOtherVersion: { noteState.showsReloadConfirmation = true })
        } else if let errorMessage = session.errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.circle")
                .font(.callout).foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(.red.opacity(0.08))
        }
    }

    private var readingConfiguration: ReadingConfiguration {
        ReadingConfiguration(usesReadableLineLength: workspace.usesReadableLineLength, usesStrictLineBreaks: workspace.vaultSettings.usesStrictLineBreaks,
                             colorsEnabled: preferences.isEnabled(.colors), paletteHexByName: paletteHexByName,
                             showsProperties: preferences.isEnabled(.properties), declaredPropertyTypes: session.declaredPropertyTypes, inlineTitle: inlineTitle,
                             textSize: noteTextSize, drawingVersion: workspace.drawingVersion,
                             embeddedFileChangeCounts: workspace.embeddedFileChanges.counts, indexVersion: workspace.indexVersion,
                             mapsReadAloudSourceLocations: workspace.readAloud.map { reader in
                                 reader.sourceIdentifier == session.path.rawValue && (reader.isPreparing || reader.session.document != nil)
                             } ?? false,
                             pluginCodeBlockLanguages: workspace.communityPlugins.codeBlockLanguages,
                             runsPluginPostProcessors: workspace.communityPlugins.runsMarkdownPostProcessors,
                             marksUnresolvedLinks: workspace.noteTheme != nil, usesPhoneEmbeds: SettingsDevice.current == .phone,
                             diagramFontPostScriptName: workspace.noteTypography.diagramFontPostScriptName,
                             drawsCover: drawsCovers, drawsPageLook: preferences.isEnabled(.pageLook),
                             noteIconLinkPrefixes: noteIcons?.linkPrefixes ?? .none)
    }

    /// Covers are drawn while the core plugin is on, on a phone as everywhere else.
    private var drawsCovers: Bool { preferences.isEnabled(.pageLook) }

    /// The note's name above its text, without `.md` as Obsidian and Notion write a page's title, whatever Settings ›
    /// Files and Links › Show File Extensions says for the tab and the file list. The phone and the Mac leave it out when
    /// the note opens with a heading that is its name, which then names it once.
    private var inlineTitle: String? {
        guard workspace.showsInlineTitle else { return nil }
        let isNameOnlyHeading = SettingsDevice.current != .pad && InlineTitleVisibility.isName(session.path.stem, openingHeading: session.openingHeading)
        return isNameOnlyHeading ? nil : session.path.stem
    }

    private var editorConfiguration: EditorConfiguration {
        EditorConfiguration(mode: viewMode == .source ? .source : .livePreview, usesReadableLineLength: workspace.usesReadableLineLength,
                            textSize: noteTextSize, typography: workspace.noteTypography, theme: workspace.noteTheme, usesSpellChecking: workspace.usesSpellChecking,
                            formatsCodeBlocks: preferences.formatsCodeBlocks, codeColorTheme: preferences.codeColorTheme, colorsEnabled: preferences.isEnabled(.colors), paletteHexByName: paletteHexByName,
                            editingBehavior: EditingBehavior(settings: workspace.vaultSettings), accentHex: preferences.accentHex,
                            inlineTitle: inlineTitle, headingGrowth: headingGrowth)
    }

    /// Add Property for the menus and the row under the title, which keep it after the note's tab closes, so it holds the
    /// workspace and the session weakly.
    private var addPropertyAction: () -> Void {
        { [weak workspace, weak session] in
            if let workspace, let session { session.beginAddingProperty(editingMode: workspace.defaultEditingMode) }
        }
    }

    /// Pinching the note changes the vault's font size, when Settings › Appearance › Font ›
    /// Quick Font Size Adjustment is on.
    private var quickFontSizeAdjustment: QuickFontSizeAdjustment? {
        guard workspace.adjustsNoteFontSizeQuickly else { return nil }
        return QuickFontSizeAdjustment(currentSize: { [workspace] in workspace.noteBaseFontSize },
                                       setSize: { [workspace] size in workspace.setNoteBaseFontSize(size) })
    }

    /// The theme's page color behind the note, which also presents the cover pickers: on a view of their own, apart from
    /// the note's photo picker and file importer.
    private var pageBackground: some View {
        // The clear view stays when the theme has no page color, so the pickers always have a view to present from.
        ZStack { Color.clear; NoteThemeBackground(theme: workspace.noteTheme) }
            .modifier(NoteCoverPicking(source: $noteState.coverSource, destination: workspace.coverDestination(for: session, purpose: noteState.picturePurpose)))
    }

    /// How the reading view's Properties panel writes a change; nil makes it read-only. On the phone the reading view
    /// only shows properties: they are edited in Live Preview and Source mode.
    private var readingViewPropertyUpdate: (([NoteProperty]) -> Void)? {
        guard preferences.isEnabled(.properties), SettingsDevice.current != .phone else { return nil }
        return { [session] properties in session.replaceProperties(properties) }
    }

    /// The inline title renames the note in Live Preview and Source mode on the phone and the iPad, as Obsidian's apps
    /// do, so New Note names a note there (#409); the reading view and the Mac, whose title is a label, show it as text.
    private var inlineTitleRenaming: InlineTitleRenaming? {
        guard SettingsDevice.current != .mac, isEditing, inlineTitle != nil else { return nil }
        return workspace.inlineTitleRenaming(of: session)
    }

    /// The cover and the icon above the title in Live Preview with their Change and Remove, on every device since
    /// 2026-12-14 (the Mac's), and the phone's Add Property under a new note's title and its Add Property sheet's Icon and
    /// Cover, in Live Preview and Source mode. Nil in the reading view, and while properties or icons are off.
    private var noteAdditions: NoteAdditionActions? {
        guard isEditing, preferences.isEnabled(.properties), preferences.isEnabled(.pageLook) else { return nil }
        var actions = NoteAdditionActions(
            addEmoji: { noteState.iconPickerRequest = NoteIconPickerRequest(currentIcon: NoteIconEditing.icon(in: session.text)) },
            addCover: { source in noteState.picturePurpose = .cover; noteState.coverSource = source },
            removeCover: { [session, workspace] in
                do { try session.setCover(nil) } catch { workspace.errorMessage.report(error) }
            },
            addDetails: { [session] in
                if session.viewMode == .livePreview { session.beginAddingPropertyInPanel() } else { session.beginTypingPropertyInSource() }
            })
        // The cover and the icon drawn above the title in Live Preview (`NotePageHeader`).
        actions.removeIcon = { [session, workspace] in do { try session.setIcon(nil) } catch { workspace.errorMessage.report(error) } }
        actions.chooseIconPicture = { source in noteState.picturePurpose = .icon; noteState.coverSource = source }
        actions.setCoverPosition = { [session, workspace] focus in do { try session.setCoverPosition(focus) } catch { workspace.errorMessage.report(error) } }
        actions.findPicture = { [workspace, path = session.path] source in await workspace.notePicture(source, from: path) }
        return actions
    }

    /// The editor toolbar's buttons that need this pane.
    private var editorActions: EditorActions {
        var actions = EditorActions()
        actions.attach = { noteState.showsAttachmentPicker = true }
        actions.choosePhoto = { noteState.showsPhotoPicker = true }
        actions.offersBase = preferences.isEnabled(.bases)
        #if canImport(UIKit)
        if Self.canTakePhotos { actions.takePhoto = { noteState.showsCamera = true } }
        if DocumentScanner.isSupported { actions.scanDocument = { noteState.showsDocumentScanner = true } }
        #endif
        actions.insertAttachment = { [workspace, session] data, stem, fileExtension, range in
            workspace.saveAttachmentInOrder(data, stem: stem, fileExtension: fileExtension, into: session, at: range)
        }
        if CreationKind.notebook.canBeEditedOnThisDevice {
            actions.newNotebook = { [document, session] in document.notebookInsertion = NotebookInsertionRequest(session: session) }
        }
        actions.insertLinkToVaultFile = { [workspace, session] path, range in
            workspace.insertLinkInOrder(to: path, into: session, at: range)
        }
        actions.reportProblem = { [workspace] error in workspace.errorMessage.report(error) }
        #if canImport(UIKit)
        if preferences.isEnabled(.drawings) {
            actions.draw = { [workspace, session] in workspace.beginNewDrawing(in: session) }
            // Only the focused side answers, so a PDF on the other side keeps its double-tap.
            // On a drawing or an image it opens that; elsewhere it starts a new drawing.
            if isFocused && preferences.drawsOnPencilDoubleTap {
                actions.drawOnPencilDoubleTap = { [workspace, session] in Task { await workspace.beginDrawingAtCursor(in: session) } }
            }
        }
        #endif
        actions.beginEditing = { [workspace, tabID] in
            workspace.activateTab(tabID)
            workspace.readMathSnippetsIfChanged()
            workspace.pluginsActingHere()
        }
        actions.textDidChange = { [workspace] in workspace.pluginsActingHere() }
        if SettingsDevice.current == .mac, preferences.isEnabled(.properties) {
            actions.addProperty = addPropertyAction
        }
        actions.quickFontSize = quickFontSizeAdjustment
        let pluginHost = workspace.communityPlugins
        if pluginHost.isRuntimeRunning && (pluginHost.hasEditorSuggestions || pluginHost.hasEditorChangeListeners) {
            actions.pluginEditorDidChange = { [pluginHost, session] in pluginHost.editorDidChange(in: session) }
        }
        if pluginHost.isRuntimeRunning && pluginHost.hasPasteListeners {
            actions.pluginPaste = { [workspace, session] text, html in await workspace.pluginsActingHere().offerPaste(into: session, text: text, html: html) }
        }
        if pluginHost.isRuntimeRunning && pluginHost.hasDropListeners {
            actions.pluginDrop = { [workspace, session] files, text in await workspace.pluginsActingHere().offerDrop(into: session, files: files, text: text) }
        }
        if workspace.communityPlugins.hasEditorMenuItems {
            #if canImport(UIKit)
            actions.pluginEditMenuElement = { [workspace] in workspace.pluginsActingHere().editorMenuElement() }
            #elseif canImport(AppKit)
            actions.pluginContextMenuItems = { [workspace] in await workspace.pluginsActingHere().editorMenuItems() }
            #endif
        }
        actions.followLinkElsewhere = { [workspace, session] target, isWiki, placement in
            Task { await workspace.follow(target, from: session.path, isWiki: isWiki, placement: placement) }
        }
        return actions
    }

    /// The editor's actions with the note's slash commands, for the editor alone: the menus
    /// made from `editorActions` need no entries of their own.
    private var editorActionsWithSlashCommands: EditorActions {
        var actions = editorActions
        actions.slashCommands = makeSlashCommands(editorActions: actions)
        if preferences.isEnabled(.mathSnippets) { actions.mathSnippets = workspace.mathSnippets }
        // The phone's keyboard bar: Commands opens the palette, and the Aa panel's text colour offers the vault's colours.
        actions.insertTemplate = editorContextMenuActions.template
        actions.openCommandPalette = showCommandPalette.map { showCommandPalette in { showCommandPalette.show() } }
        if preferences.isEnabled(.colors) {
            actions.textColors = preferences.colorPalette
            actions.addTextColor = { [preferences] hex in preferences.colorPalette = FavoriteColorEditing.adding(hex: hex, to: preferences.colorPalette) }
        }
        return actions
    }

    /// Follows a link from this note. Its tab is focused first, so the link opens on this
    /// side of the split even when the other side was focused.
    private func follow(_ target: String, isWiki: Bool, placement: TabPlacement = .currentTab) {
        workspace.activateTab(tabID)
        Task { await workspace.follow(target, from: session.path, isWiki: isWiki, placement: placement) }
    }

    /// Opens an embedded PDF in the PDF view at a zero-based page, for an embed's "Open in
    /// PDF View" in either view mode. Unlike a page link, which leaves the note focused, it
    /// takes the person to the PDF: to its tab, or to the other side where it is open.
    private func openPDF(_ path: VaultPath, at pageIndex: Int) {
        workspace.activateTab(tabID)
        Task { await workspace.open(path, pdfPageIndex: pageIndex) }
    }

    /// Applies an editing command from a menu to the note.
    private func run(_ command: EditorCommand) {
        if session.runsOnEachSelection(command) { return }
        guard let edit = MarkdownEditing.edit(for: command, in: session.text as NSString, selection: session.selection,
                                              indentUnit: workspace.vaultSettings.indentUnit, tabSize: workspace.vaultSettings.tabSize) else { return }
        session.apply(edit)
    }

    /// Wraps the selection in Obsidian's Colors syntax, or a placeholder when nothing is
    /// selected, so the markup shows. The toolbar's Color menu and the editor's context
    /// menu write it alike. In an HTML colour span, as Notion's imported colours are, the span takes the colour instead.
    private func insertColor(hex: String, placeholder: String) {
        let command = EditorCommand.textColor(hex: hex, paletteHexByName: paletteHexByName)
        if session.runsOnEachSelection(command) { return }
        if let recolored = HTMLColorSpans.recoloring(in: session.text as NSString, selection: session.selection, hex: hex) { return session.apply(recolored) }
        // Over several lines each line's text takes the colour, so a list stays a list.
        if session.selection.length > 0,
           let colored = MarkdownEditing.edit(for: command, in: session.text as NSString, selection: session.selection,
                                              indentUnit: workspace.vaultSettings.indentUnit) {
            return session.apply(colored)
        }
        session.insert("~={\(hex)}\(placeholder)=~")
    }

    #if os(macOS)
    /// What decides whether, and with what, this pane gives the menu bar its Format and Insert menus.
    private var editorMenuRegistrationKey: EditorMenuRegistrationKey {
        EditorMenuRegistrationKey(isEditingInFocusedSide: isFocused && isEditing, session: ObjectIdentifier(session),
                                  colors: preferences.isEnabled(.colors) ? preferences.colorPalette : nil, offersTemplates: showTemplatePicker != nil,
                                  offersProperties: SettingsDevice.current == .mac && preferences.isEnabled(.properties))
    }

    /// The menu bar's Format and Insert menus follow the note being edited in the focused side. They
    /// are made from this pane as it is now, so the key above names everything they depend on.
    private func updateEditorMenuRegistration(_ key: EditorMenuRegistrationKey) {
        guard key.isEditingInFocusedSide else {
            workspace.editorMenus.unregister(tabID: tabID)
            return
        }
        let menuActions = menuBarAndToolbarActions, paneActions = editorActions
        workspace.editorMenus.register(tabID: tabID) {
            EditorMenuEntries(format: EditorContextMenuContent.formatMenuEntries(actions: menuActions),
                              insert: EditorContextMenuContent.insertMenuEntries(actions: menuActions, editorActions: paneActions))
        }
    }
    #endif

    /// Runs the phone's Add entries from a `/` list or the reading view.
    private func addEntryRunner(actions paneActions: EditorActions) -> NoteAddEntryRunner {
        NoteAddEntryRunner(session: session, actions: paneActions, run: { command in run(command) }, editingMode: workspace.defaultEditingMode)
    }

    /// The entries a `/` lists in the note, made from this pane as it is now; nil while Slash
    /// Commands is off. The editor keeps them (`EditorActions.slashCommands`).
    private func makeSlashCommands(editorActions paneActions: EditorActions) -> SlashCommandSource? {
        guard preferences.isEnabled(.slashCommands) else { return nil }
        let windowCommands = windowPaletteCommands
        var menus = SlashCommandSource.NoteMenus(
            actions: editorContextMenuActions,
            entries: { actions in EditorContextMenuContent.slashMenuEntries(actions: actions, editorActions: paneActions) },
            commandEdit: { [workspace] command, text, selection in
                MarkdownEditing.edit(for: command, in: text, selection: selection,
                                     indentUnit: workspace.vaultSettings.indentUnit, tabSize: workspace.vaultSettings.tabSize)
            },
            noteText: { [session] in session.text as NSString })
        // On the phone a `/` lists the Add button's entries first, as the Add button shows them.
        if SettingsDevice.current == .phone { menus.listAddEntriesFirst(addEntryRunner(actions: paneActions)) }
        return SlashCommandSource(menus: menus, paletteCommands: { windowCommands?.commands() ?? [] })
    }

    /// What the editor's context menu (right-click on the Mac, the edit menu on the iPad)
    /// does through this pane: the toolbar's own paths, so undo and the selection afterwards
    /// behave the same.
    private var editorContextMenuActions: EditorContextMenuActions {
        var openTemplatePicker: (() -> Void)?
        if let showTemplatePicker {
            openTemplatePicker = { [workspace, tabID] in
                workspace.activateTab(tabID)
                showTemplatePicker.show()
            }
        }
        var actions = EditorContextMenuActions(
            run: { command in run(command) },
            noteState: { [session] in (session.text as NSString, session.selection) },
            apply: { [session] edit in session.apply(edit) },
            insertBlock: { [session] block in session.insertBlockFromMenu(block) },
            colors: preferences.isEnabled(.colors) ? preferences.colorPalette : nil,
            insertColor: { hex, placeholder in insertColor(hex: hex, placeholder: placeholder) },
            linkToNote: { noteState.showsLinkPicker = true },
            template: openTemplatePicker,
            offersBase: preferences.isEnabled(.bases),
            pickOtherColor: preferences.isEnabled(.colors) ? { pickOtherTextColor() } : nil,
            addToFavorites: { [preferences] hex in preferences.colorPalette = FavoriteColorEditing.adding(hex: hex, to: preferences.colorPalette) },
            chooseBaseEmbed: { noteState.showsBaseEmbedPicker = true })
        // Insert › Icon… and Cover, on every device: the Mac had no way to add either but typing their properties.
        let pageLook = noteAdditions
        actions.addIcon = pageLook?.addEmoji
        actions.addCover = pageLook?.addCover
        return actions
    }

    /// What the Format and Insert menus outside the text do: they also act on a table's cell being edited.
    private var menuBarAndToolbarActions: EditorContextMenuActions {
        editorContextMenuActions.followingEditedTableCell(in: session.blockViews, paletteHexByName: paletteHexByName)
    }

    /// Other Color… of the Color menus: the system colour picker on the text's colour (a sheet on iOS, the colour panel
    /// on the Mac), which colours the selection, or the word at the cursor, in the colour chosen, as the Aa panel's does.
    private func pickOtherTextColor() {
        let paletteHexByName = paletteHexByName
        let startingHex = TextColorEditing.colorHex(ofLinesAround: session.selection, in: session.text as NSString,
                                                    paletteHexByName: paletteHexByName)
        // The Mac's colour panel stays open when another note is opened: this note is coloured only while it is edited on
        // screen, never out of sight, and it is not kept in memory for the panel.
        let indentUnit = workspace.vaultSettings.indentUnit, tabSize = workspace.vaultSettings.tabSize
        let colorText: (String) -> Void = { [weak session] hex in
            session?.applyWhileShown(.textColor(hex: hex, paletteHexByName: paletteHexByName), indentUnit: indentUnit, tabSize: tabSize)
        }
        #if canImport(UIKit)
        guard let view = otherTextColorAnchor.view else { return }
        OtherColorPicker.present(from: view, startingHex: startingHex, choose: colorText)
        #elseif canImport(AppKit)
        MacMarkupColorPanel.shared.open(with: startingHex.flatMap(NSColor.init(graphiteHex:)) ?? .gray) { chosen in
            if let hex = Color(nsColor: chosen).sRGBHex { colorText(hex) }
        }
        #endif
    }

    /// What Live Preview's rendered blocks need; nil in Source mode.
    private var livePreviewEnvironment: LivePreviewEnvironment? {
        guard viewMode == .livePreview, let root = workspace.folderAccess?.root else { return nil }
        let notePath = session.path
        return LivePreviewEnvironment(
            calloutFoldNote: (workspace.calloutFolds, notePath.rawValue), drawsCalloutLayouts: preferences.isEnabled(.pageLook),
            root: root, textSize: noteTextSize, typography: workspace.noteTypography, theme: workspace.noteTheme, codeColorTheme: preferences.codeColorTheme,
            colorsEnabled: preferences.isEnabled(.colors), paletteHexByName: paletteHexByName, drawingVersion: workspace.drawingVersion,
            embeddedFileChanges: workspace.embeddedFileChanges,
            resolve: { [workspace] target, isWiki in await workspace.resolveLink(target, from: notePath, isWiki: isWiki) },
            open: { [workspace] path in Task { await workspace.open(path) } },
            follow: { [workspace] target, isWiki in Task { await workspace.follow(target, from: notePath, isWiki: isWiki) } },
            openPDF: openPDF, embeddedPDFSessions: workspace.embeddedPDFSessions, mediaPlayers: session.mediaPlayers,
            updateProperties: preferences.isEnabled(.properties) ? { [session] properties in session.replaceProperties(properties) } : nil,
            declaredPropertyTypes: session.declaredPropertyTypes,
            propertySuggestions: preferences.isEnabled(.properties) ? workspace.propertySuggestionLookup(linkingFrom: session.path) : nil,
            renameProperty: { [session] key, newName in session.renameProperty(key, to: newName) },
            propertyEntry: session.propertyEntry, blockViews: session.blockViews,
            noteAdditions: noteAdditions,
            baseContext: workspace.baseEmbedContext(for: notePath),
            viewImage: viewImage, viewVideo: viewVideo, saveImageToPhotos: workspace.savePictureToPhotos, editDrawing: drawingEditor, drawOnImage: imageDrawing,
            pictureTabOpening: workspace.pictureTabOpening,
            indexVersion: workspace.indexVersion,
            // Reading view's column, a little wider than Live Preview's, bounds the decode.
            embeddedImageColumnWidth: workspace.usesReadableLineLength ? ReadingConfiguration.readableColumnWidth(forTextSize: noteTextSize) : nil,
            readingContext: workspace.readAloud.map { reader in LivePreviewReadingContext(controller: reader, path: session.path) },
            lassoNoteDestination: LassoNoteDestination.note(session, in: workspace),
            pluginCodeBlocks: workspace.communityPlugins.hostWhilePluginsAreOn,
            pluginsTurnOnOffer: workspace.communityPlugins.turnOnOfferWhilePluginsAreOff,
            pluginCodeBlockLanguages: workspace.communityPlugins.codeBlockLanguages,
            notePath: notePath,
            linksOfNote: { [workspace] embeddedNote in
                LivePreviewEnvironment.NoteLinks(
                    resolve: { target, isWiki in await workspace.resolveLink(target, from: embeddedNote, isWiki: isWiki) },
                    follow: { target, isWiki in Task { await workspace.follow(target, from: embeddedNote, isWiki: isWiki) } })
            },
            usesStrictLineBreaks: workspace.vaultSettings.usesStrictLineBreaks,
            // Read when a callout or table is drawn, never in a view's body, so typing does not draw them again.
            noteText: { [session] in session.text },
            toggleTask: { [session] location in session.toggleTask(at: location) },
            tagSearch: tagSearch, noteSnapshots: noteSnapshots, newTableCellEditing: session.newTableCellEditing)
    }

    /// Shows the notes with a tag in the sidebar's search, which a tag in the note opens.
    private var tagSearch: ReadingTagSearch {
        ReadingTagSearch(providerIdentity: ObjectIdentifier(workspace)) { [workspace] tag in
            workspace.searchForTag(tag)
            workspace.searchFocusRequest += 1
        }
    }

    /// What the reading view's pictures do: zoom, edit a drawing, draw on a picture, open in a tab.
    private var readingImageActions: ReadingImageActions {
        ReadingImageActions(providerIdentity: ObjectIdentifier(workspace), viewImage: viewImage, editDrawing: drawingEditor, drawOnImage: imageDrawing,
                            tabOpening: workspace.pictureTabOpening, viewVideo: viewVideo, saveToPhotos: workspace.savePictureToPhotos)
    }

    /// Opens a drawing in the editor, where the platform and preferences allow it.
    /// Zooms into an image over the window, remembering its note so the zoom can offer to draw on it.
    private var viewImage: (VaultPath) -> Void {
        let showInViewer = showInViewer
        return { path in showInViewer(path, nil) }
    }

    /// Shows a video full screen in the phone's and the iPad's picture viewer, among the note's pictures and videos,
    /// playing in its embed's player; nil on the Mac, where a video full screen has a window of its own.
    private var viewVideo: ((VaultPath, EmbeddedMediaPlayback) -> Void)? {
        guard PictureViewerKind.shown(on: SettingsDevice.current) == .gallery else { return nil }
        let showInViewer = showInViewer
        return { path, playback in showInViewer(path, playback) }
    }

    /// Opens the viewer on a picture or a video of the note, with the note's other pictures and videos; a video opened from
    /// its embed comes with the embed's player, so it plays on from where it was.
    private var showInViewer: (VaultPath, EmbeddedMediaPlayback?) -> Void {
        { [workspace, session] path, playback in
            workspace.viewedImageNote = session.path
            let gallery = PictureGallery.forNote(
                session, opening: path, root: workspace.folderAccess?.root, calloutFolds: workspace.calloutFolds,
                resolve: { [weak workspace, notePath = session.path] target, isWiki in await workspace?.resolveLink(target, from: notePath, isWiki: isWiki) },
                showPicture: { [weak workspace] shownPath in workspace?.viewedPicture?.turn(to: shownPath) })
            gallery?.mediaPlayers = session.mediaPlayers
            #if canImport(UIKit)
            gallery?.openedPlayback = playback
            gallery?.videoDownloads = workspace.videoDownloads
            #endif
            withAnimation(GraphiteMotion.animation(for: .surface)) { workspace.viewedPicture = ViewedPicture(path: path, gallery: gallery) }
        }
    }

    /// Opens the drawing editor over an image of this note; the note then shows the drawing.
    private var imageDrawing: ((VaultPath) -> Void)? {
        #if canImport(UIKit)
        guard preferences.isEnabled(.drawings) else { return nil }
        return { [workspace, session] path in Task { await workspace.beginDrawingOnImage(at: path, fromNote: session.path) } }
        #else
        return nil
        #endif
    }

    private var drawingEditor: ((VaultPath) -> Void)? {
        #if canImport(UIKit)
        guard preferences.isEnabled(.drawings) else { return nil }
        return { [workspace] path in Task { await workspace.beginEditingDrawing(at: path) } }
        #else
        return nil
        #endif
    }

    private var paletteHexByName: [String: String] { preferences.colorPaletteHexByName }

    #if os(macOS)
    /// The Mac's Format and Insert menus, in every view so the buttons after them keep their places.
    @ToolbarContentBuilder private var macFormatAndInsertItems: some ToolbarContent {
        // A group of their own, in every view, so the buttons after it keep their places: it used to leave while the note was
        // read, and the buttons after it moved (2026-12-14). Its menus are dimmed while the note is read. A group that comes
        // and goes made SwiftUI make the items and the menus' items again (`Docs/View-switching-speed-todo.md` section 2).
        if !isCompactWidth {
            ToolbarItemGroup(placement: .primaryAction) { Group {
                // Made when opened: SwiftUI's menus made all their entries each time the bar came back (section 5 of
                // Docs/Memory-and-speed-Mac-todo.md).
                ToolbarMenuMadeOnClick(title: "Format", systemImage: "textformat") {
                    formatMenuItems
                    Divider()
                    lineWidthPicker
                }
                .help("Format")
                .disabled(!isEditing)
                ToolbarMenuMadeOnClick(title: "Insert", systemImage: "paperclip") { insertMenuItems }
                    .help("Insert")
                    .disabled(!isEditing)
            }.tint(.primary)
            // No ▾ beside the symbol: a menu in the Mac toolbar drew one, five arrows in one bar (2026-12-12).
            .menuIndicator(.hidden) }
            // Folded first in a narrow window, so More stays beside the view control in every view: folded like the rest,
            // AppKit folded More, the bar's last items, while Format and Insert stayed, and More moved between the views.
            .foldedFirstWhenNarrow()
        }
    }
    #endif

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // Neutral icons, as in Obsidian; the accent is kept for links, selection, and toggles.
        // A compact width shows only the view control and More, as Obsidian mobile's header does: the
        // keyboard's toolbar formats, attaches, draws, undoes and redoes while typing.
        #if os(macOS)
        macFormatAndInsertItems
        #endif
        ToolbarItemGroup(placement: .primaryAction) { Group {
            #if canImport(UIKit)
            // On an iPad the keyboard's toolbar formats and inserts while typing, so
            // Format and Insert wait in More, as on a phone; the Mac has no such toolbar.
            // Drawn by the system in the bar: its tooltip and hint, no bubble (see LinksInspectorToolbarButton).
            if isEditing && !isCompactWidth { drawButton.explained(.draw, showsOnLongPress: false) }
            #endif
            if !usesDocumentControlRow {
                #if canImport(UIKit)
                // An iPad's keyboard toolbar leaves Undo and Redo to the toolbar, also when
                // the window is as narrow as a phone's.
                if isEditing && (!isCompactWidth || UIDevice.current.userInterfaceIdiom == .pad) {
                    UndoRedoButtons(availability: session.undoAvailability)
                }
                #endif
            }
            #if os(macOS)
            ToolbarMenuMadeOnClick(title: "More", systemImage: "ellipsis") { moreMenuItems }
                .help("More")
            #endif
        }.tint(.primary) }
        // In every view and on every platform, so the view control beside it never moves (the iPhone review of
        // 2026-12-02; the Mac since 2026-12-07). Items of their own: where the bar is too narrow, as beside the phone's
        // Back and Home, Add goes into ••• and the view control stays (2026-12-04). The iPad keeps it in the window's
        // bar also where Undo and Redo move to the tab bar: the title shortens first, and the bar's other buttons go
        // to ••• before it.
        if usesPhoneNoteBar {
            ToolbarItem(placement: .primaryAction) { NoteBarAddMenu(runner: addEntryRunner(actions: editorActions)).tint(.primary) }
        }
        ToolbarItem(placement: .primaryAction) { NoteViewModeControl(mode: viewMode) { newMode in viewMode = newMode }.tint(.primary) }
            .keptInViewWhenNarrow()
        if !isCompactWidth {
            ToolbarItem(placement: .primaryAction) {
                LinksInspectorToolbarButton(isShown: $showsLinksInspector).tint(.primary)
            }
        }
        #if os(iOS)
        // The system's overflow menu (•••) holds the More commands together with whatever the
        // bar has no room for, so there is one such menu, also on iPhone Duo's side bar.
        // Its icons take the tint of the items themselves: the column's accent, faint on the menu's
        // material in the dark, reached them past the bar's own (HUNT-280).
        ToolbarOverflowMenu { noteMenuItems.tint(.primary) }
        #endif
    }

    #if os(macOS)
    /// Rename… (the file tree's row, as its own menu renames) and Share…, which a phone's menu has on its first level.
    @ViewBuilder private var macRenameAndShareButtons: some View {
        Button("Rename…", menuSymbol: VaultEntryAction.rename.systemImage) { workspace.perform(.rename, on: session.path) }
        FileShareMenuButton(path: session.path, vaultRoot: workspace.folderAccess?.root, shareNote: workspace.shareNote(at:),
                            shareFiles: workspace.shareFiles(at:))
    }
    #endif

    /// "Line Width: Narrow / Wide", Readable Line Length as Settings changes it (HUNT-324): in
    /// the Format menu while the note is written, and in More while it is read, with no Format menu.
    private var lineWidthPicker: some View {
        NoteLineWidthPicker { [workspace] changes in workspace.lineWidthBinding(changes: changes) }
    }

    /// The Format and Insert menus are the context menu's items, the Mac menu bar's too
    /// (`EditorContextMenuContent`): they never differ.
    @ViewBuilder private var formatMenuItems: some View {
        EditorMenuEntriesView(entries: EditorContextMenuContent.formatMenuEntries(actions: menuBarAndToolbarActions))
    }

    @ViewBuilder private var insertMenuItems: some View {
        EditorMenuEntriesView(entries: EditorContextMenuContent.insertMenuEntries(actions: menuBarAndToolbarActions, editorActions: editorActions))
    }

    #if canImport(UIKit)
    /// Edits the drawing at the cursor, draws on the image there, or starts a new drawing.
    @ViewBuilder private var drawButton: some View {
        if preferences.isEnabled(.drawings) {
            if let drawingAtCursor = noteState.drawingAtCursor {
                Button("Edit Drawing", systemImage: "pencil.tip.crop.circle") { Task { await workspace.beginEditingDrawing(at: drawingAtCursor) } }
            } else if let imageAtCursor = noteState.imageAtCursor {
                Button("Draw on Image", systemImage: "pencil.tip.crop.circle.badge.plus") {
                    Task { await workspace.beginDrawingOnImage(at: imageAtCursor, fromNote: session.path) }
                }
            } else {
                Button("Draw", systemImage: "pencil.tip.crop.circle.badge.plus") { workspace.beginNewDrawing(in: session) }
            }
        }
    }
    #endif

    @ViewBuilder private var readAloudMenu: some View {
        Menu("Read Aloud", menuSymbol: "speaker.wave.2") {
            Button("Read Document") { startReading() }
            Button("Choose Section…") { noteState.showsReadingSections = true }
            if isEditing {
                // These look at the selection when chosen, not while the menu is built: the
                // toolbar's menus followed the cursor and were all built again at every
                // keystroke.
                Button("Read Selection") {
                    guard session.selection.length > 0 else {
                        workspace.errorMessage = "Select the text to read first."
                        return
                    }
                    startReading(range: session.selection, scope: "Selected text")
                }
                Button("Read From Here") {
                    startReading(range: NSRange(location: session.selection.location, length: max(0, session.text.utf16.count - session.selection.location)), scope: "From cursor to end")
                }
                Divider()
                Button("Set Reading Start") { noteState.readingStartOffset = session.selection.location }
                if let start = noteState.readingStartOffset {
                    Button("Read Through Here") {
                        guard session.selection.location >= start else {
                            workspace.errorMessage = "Put the cursor after the reading start first."
                            return
                        }
                        let end = session.selection.length > 0 ? NSMaxRange(session.selection) : min(session.selection.location + 1, session.text.utf16.count)
                        startReading(range: NSRange(location: start, length: max(0, end - start)), scope: "Chosen start and end")
                    }
                }
            }
        }
        .disabled(workspace.isRecordingInAnyWindow)
        if workspace.isRecordingInAnyWindow { Text("Finish recording to read aloud.") }
    }

    /// The note's line width while it is read, when there is no Format menu. Every platform has the three views in the
    /// window's bar (`NoteViewModeControl`); a phone has Page Width beside Format and Insert in every view.
    @ViewBuilder private var viewChoices: some View {
        if !isEditing && !usesPhoneNoteBar { lineWidthPicker }
    }

    @ViewBuilder private var localGraphButton: some View {
        if preferences.isEnabled(.graph) {
            Button("Local Graph", menuSymbol: "point.3.filled.connected.trianglepath.dotted") {
                workspace.sidePanels.inspectorPanel = .graph
                showsLinksInspector = true
            }
        }
    }

    /// Show on Map: the vault's map centred on this note, or Pick on Map for it when it has no place.
    @ViewBuilder private var showOnMapButton: some View {
        if preferences.isEnabled(.map) {
            Button("Show on Map", menuSymbol: "map") { workspace.showOnMap(session.path) }
        }
    }

    @ViewBuilder private var foldingAndSavingButtons: some View {
        Button("Fold All", menuSymbol: "rectangle.compress.vertical") { session.foldAll() }
        Button("Unfold All", menuSymbol: "rectangle.expand.vertical") { session.unfoldAll() }
            .disabled(session.foldedKeys.isEmpty)
        Button("Save Now", menuSymbol: "square.and.arrow.down") { Task { try? await session.save() } }
    }

    /// The phone's note menu (`PhoneNoteMoreMenu`: one screen, one level of submenus), else the More menu.
    @ViewBuilder private var noteMenuItems: some View {
        if isCompactWidth && PencilToolbarStyle.isPhone {
            PhoneNoteMoreMenu(isEditing: isEditing,
                commands: workspace.phoneNoteMenuCommands(for: session, rename: renameDocument) { showsLinksInspector = true },
                addProperty: { session.beginAddingProperty(editingMode: workspace.defaultEditingMode) },
                menuEntries: { PhoneNoteMenuEntries(actions: menuBarAndToolbarActions, editorActions: editorActions) }) { readAloudMenu }
        } else {
            moreMenuItems
        }
    }

    /// The More menu of an iPad, a Mac, and an iPad window as narrow as a phone.
    @ViewBuilder private var moreMenuItems: some View {
        if workspace.readAloud != nil { readAloudMenu }
        viewChoices
        // The phone's first level: the name field of a new property, with the keyboard (Obsidian's "Add file property").
        if isCompactWidth || SettingsDevice.current == .mac, preferences.isEnabled(.properties) {
            Button("Add Property…", menuSymbol: "list.bullet.rectangle") { session.beginAddingProperty(editingMode: workspace.defaultEditingMode) }
        }
        #if canImport(UIKit)
        if usesPhoneNoteBar {
            // A phone's menu keeps the same entries whether the note is written or read.
            PhoneNoteMenuWritingEntries(isEditing: isEditing, lineWidth: { [workspace] changes in workspace.lineWidthBinding(changes: changes) }) {
                formatMenuItems
            } insert: { insertMenuItems } draw: { drawButton }
        } else if isEditing {
            Section {
                Menu("Format", systemImage: "textformat") {
                    formatMenuItems
                    Divider()
                    lineWidthPicker
                }
                .help("Format")
                Menu("Insert", systemImage: "paperclip") { insertMenuItems }
                    .help("Insert")
                if isCompactWidth { drawButton }
            }
        }
        #endif
        if isCompactWidth {
            Section {
                // Beside each other on a phone, as the menu has a phone's height to fit in (HUNT-277).
                ControlGroup {
                    // A sheet at this width, not a sidebar: named and drawn as the iPhone's bar shows it.
                    Button("Links and Outline", systemImage: "link") { showsLinksInspector.toggle() }
                    localGraphButton
                    showOnMapButton
                }
            }
        }
        // A phone's menu shows about twelve rows before it scrolls, with room left below it (HUNT-277, seen 2026-11-16):
        // there, folding and saving are one row of three.
        if isCompactWidth { ControlGroup { foldingAndSavingButtons } } else { foldingAndSavingButtons }
        if !isCompactWidth { localGraphButton; showOnMapButton }
        #if os(macOS)
        macRenameAndShareButtons
        #endif
        // The file's own commands in one submenu: the menu ran to 25 entries, cut off at about 520 points of a
        // phone's screen, and had neither Move nor Delete.
        NoteFileMenu(path: session.path, openingLink: workspace.openingLink(to: session.path), vaultRoot: workspace.folderAccess?.root,
                     showFileRecovery: preferences.isEnabled(.fileRecovery) ? { workspace.fileRecoveryRequest = FileRecoveryRequest(path: session.path) } : nil,
                     share: SettingsDevice.current == .mac ? nil : { workspace.shareNote(at: session.path) },
                     saveImagesToPhotos: workspace.saveNoteImagesCommand(for: session),
                     rename: isCompactWidth ? renameDocument.map { renameDocument in { renameDocument.rename() } } : nil,
                     move: { workspace.perform(.moveTo, on: session.path) },
                     deleteTitle: VaultEntryAction.deletionTitle(method: workspace.vaultSettings.deletionMethod),
                     delete: { workspace.perform(.delete, on: session.path) })
        pageLookAndBookmarkMenuItems
        CommunityPluginFileActionsButton(host: workspace.communityPlugins, path: session.path, source: "more-options",
                                         actInWindow: { workspace.pluginsActingHere() })
        WorkspaceMoreMenuItems()
    }

    /// Icon…, Cover and Bookmark of the More menu.
    @ViewBuilder private var pageLookAndBookmarkMenuItems: some View {
        if preferences.isEnabled(.pageLook) {
            Button("Icon…", menuSymbol: "face.smiling") {
                noteState.iconPickerRequest = NoteIconPickerRequest(currentIcon: NoteIconEditing.icon(in: session.text))
            }
            // Cover beside Icon…, which the Mac's menus lacked (persona review 2026-12-14).
            Menu("Cover", menuSymbol: PageLookKind.cover.systemImage) {
                ForEach(NoteCoverSource.allCases, id: \.self) { source in
                    Button(source.title, menuSymbol: source.systemImage) { noteState.picturePurpose = .cover; noteState.coverSource = source }
                }
            }
        }
        if preferences.isEnabled(.bookmarks) {
            let isBookmarked = workspace.bookmarks.fileBookmark(for: session.path) != nil
            Button(VaultEntryAction.bookmarkTitle(isBookmarked: isBookmarked), menuSymbol: isBookmarked ? "bookmark.slash" : "bookmark") {
                Task { await workspace.toggleBookmark(session.path) }
            }
        }
    }

    private func startReading(range: NSRange? = nil, scope: String = "Whole note") {
        guard !workspace.isRecordingInAnyWindow, let reader = workspace.readAloud, let navigator = workspace.readAloudNavigator else { return }
        reader.readMarkdown(session.text, path: session.path, range: range, scope: scope, paletteHexByName: paletteHexByName,
                            hiddenRanges: foldedRanges)
        // The whole note goes on from where it was left; the player offers Start Over.
        if range == nil {
            navigator.resumeWhenPrepared(at: navigator.rememberedLocation(for: session.path.rawValue))
        }
    }

    /// Read Aloud's ways into the editor: tap to move reading, "Read from Here", the first
    /// visible line for the floating player's "Read from Here", and the highlight's place.
    /// Nil while Read Aloud is off, so the editor offers none of them.
    private var readAloudHooks: ReadAloudEditorHooks? {
        guard let reader = workspace.readAloud, let navigator = workspace.readAloudNavigator else { return nil }
        let isReading = reader.sourceIdentifier == session.path.rawValue && reader.session.document != nil
        let session = session
        return ReadAloudEditorHooks(
            isReadingThisNote: isReading || navigator.rangeSelection != .off,
            tapped: { location in
                if let range = navigator.tapped(atSourceLocation: location) { startReading(range: range, scope: "Chosen start and end") }
            },
            readFromHere: { location in
                // The length when asked: read in the body, it made the pane depend on the text.
                let textLength = (session.text as NSString).length
                startReading(range: NSRange(location: location, length: max(0, textLength - location)), scope: "From here to the end")
            },
            registerVisibleLocation: { provider in
                navigator.visibleLocation = provider
                navigator.supportsTapToRead = true
            },
            reportHighlightFrame: { frame, window in
                if navigator.highlightFrameInWindow != frame { navigator.highlightFrameInWindow = frame }
                if navigator.windowBounds != window { navigator.windowBounds = window }
            })
    }

    /// What the person folded away in this note, which Read Aloud does not read.
    private var foldedRanges: [NSRange] {
        ReadAloudFolding.hiddenRanges(in: session.text, foldedKeys: session.foldedKeys,
                                      calloutExpansion: workspace.calloutFolds.expansion(for: session.path.rawValue),
                                      device: SettingsDevice.current.calloutDevice)
    }

    private var usesDocumentControlRow: Bool {
        usesDocumentControlRowSetting ?? DocumentToolbarLayout.usesControlRow(detailWidth: nil, horizontalSizeClass: horizontalSizeClass)
    }

    /// A phone, or an iPad window as narrow as one: no tab bar, and a lean navigation bar.
    private var isCompactWidth: Bool { horizontalSizeClass == .compact }

    /// Whether the bar is the phone's: Add beside the view control, and the phone's ••• entries.
    private var usesPhoneNoteBar: Bool { PencilToolbarStyle.isPhone }

    /// Photos arrive as JPEG, PNG, or GIF (the picker's compatible encoding turns HEIC
    /// into JPEG, which Obsidian can show).
    private func saveCopy() async {
        do { let path = try await session.saveSeparateCopy(); await workspace.open(path); await workspace.showInListings(path) }
        catch { workspace.errorMessage.report(error) }
    }

}

/// Saves the note once typing pauses, and says when the text changes. The pane's own body
/// does not read the text, so a keystroke updates this view rather than the whole pane.
private struct AutosaveDriver: View {
    let session: MarkdownSession
    let textDidChange: () -> Void

    var body: some View {
        Color.clear
            .onChange(of: session.exactText) { _, _ in textDidChange() }
            .task(id: session.exactText) {
                await session.autosave(after: .milliseconds(900)) { delay in try await Task.sleep(for: delay) }
            }
    }
}

/// Finds an editable drawing, or an image that can be drawn on, embedded where the cursor
/// rests, for the toolbar's Edit Drawing and Draw on Image buttons.
private struct DrawingAtCursorTracker: View {
    let session: MarkdownSession
    let workspace: WorkspaceModel
    /// Where it keeps the drawing and the image at the cursor.
    @Binding var noteState: MarkdownPaneNoteState
    /// The embed last checked and what it was found to be, so moving the cursor within one
    /// embed does not read its file again.
    @State private var lastCheck: (key: DrawingCheckKey, drawing: VaultPath?, image: VaultPath?)?

    /// What decides whether an embed is an editable drawing: its link, and the drawing and
    /// index versions, which change when a drawing is saved or a file changes.
    struct DrawingCheckKey: Equatable {
        let target: String
        let isWiki: Bool
        let drawingVersion: Int
        let indexVersion: Int
    }

    var body: some View {
        Color.clear.task(id: session.selection.location) { await findDrawingAtCursor() }
    }

    private func findDrawingAtCursor() async {
        do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
        guard let root = workspace.folderAccess?.root,
              let embed = EmbedLocator.embed(at: session.selection.location, in: session.text as NSString) else {
            noteState.drawingAtCursor = nil
            noteState.imageAtCursor = nil
            return
        }
        let fileExtension = (WikiLinkResolver.pathPart(embed.target) as NSString).pathExtension
        let isDrawingFormat = DrawingFormat(fileExtension: fileExtension) != nil
        guard isDrawingFormat || DocumentKind(fileExtension: fileExtension) == .image else {
            noteState.drawingAtCursor = nil
            noteState.imageAtCursor = nil
            return
        }
        let key = DrawingCheckKey(target: embed.target, isWiki: embed.isWiki,
                                  drawingVersion: workspace.drawingVersion + workspace.embeddedFileChanges.changeCount(ofEmbedTarget: embed.target),
                                  indexVersion: workspace.indexVersion)
        if let lastCheck, lastCheck.key == key {
            noteState.drawingAtCursor = lastCheck.drawing
            noteState.imageAtCursor = lastCheck.image
            return
        }
        guard let path = await workspace.resolveLink(embed.target, from: session.path, isWiki: embed.isWiki),
              let location = try? path.url(in: root) else {
            guard !Task.isCancelled else { return }
            lastCheck = (key, nil, nil)
            noteState.drawingAtCursor = nil
            noteState.imageAtCursor = nil
            return
        }
        // The check reads the file; it is cancelled with this lookup when the cursor moves on
        // before it starts, so quick cursor moves do not stack reads.
        let check = Task.detached(priority: .userInitiated) { () -> Bool in
            guard isDrawingFormat, !Task.isCancelled else { return false }
            return DrawingMetadataReader.hasEditableStrokes(at: location)
        }
        let isEditable = await withTaskCancellationHandler { await check.value } onCancel: { check.cancel() }
        guard !Task.isCancelled else { return }
        let drawing = isEditable ? path : nil
        let image = !isEditable && DrawableImages.canDrawOn(path) ? path : nil
        lastCheck = (key, drawing, image)
        noteState.drawingAtCursor = drawing
        noteState.imageAtCursor = image
    }
}

/// Obsidian's status-bar word and character count, without frontmatter. The text changes
/// with every keystroke, so it is counted off the main thread, once typing pauses.
/// The note's word and character counts, as Obsidian's Word count plugin shows them: under
/// the window's title, as its subtitle. A phone shows only the words, which fit beside the
/// title's width. Only this modifier reads the text, so typing does not rebuild the pane.
private struct WordCountDisplay: ViewModifier {
    let session: MarkdownSession
    let isShown: Bool
    let isCompactWidth: Bool
    @State private var counts: NoteTextCounts?
    /// The note `counts` were made of: another note's are not shown, and its first count does not wait for a pause.
    @State private var countedPath: VaultPath?
    /// How long typing must pause before the note is counted again.
    private static let typingPause = Duration.milliseconds(300)

    func body(content: Content) -> some View {
        // The text is read by the counter behind the note, not here: the subtitle set again
        // at every keystroke laid out the window's toolbar again and rebuilt its menus.
        countedContent(content)
            .background { WordCounter(session: session, isShown: isShown, counts: $counts, countedPath: $countedPath) }
    }

    /// Counts the note once typing pauses.
    private struct WordCounter: View {
        let session: MarkdownSession
        let isShown: Bool
        @Binding var counts: NoteTextCounts?
        @Binding var countedPath: VaultPath?

        var body: some View {
            Color.clear.task(id: isShown ? NoteTextSource(path: session.path, text: session.exactText) : nil) {
                guard isShown else { return }
                // The first count, when the note opens, does not wait for a pause.
                if counts != nil, countedPath == session.path {
                    do { try await Task.sleep(for: WordCountDisplay.typingPause) } catch { return }
                }
                let textToCount = session.text
                let newCounts = await Task.detached(priority: .utility) { NoteTextCounts(countingBodyOf: textToCount) }.value
                guard !Task.isCancelled else { return }
                if newCounts != counts { counts = newCounts }
                if countedPath != session.path { countedPath = session.path }
            }
        }
    }

    @ViewBuilder private func countedContent(_ content: Content) -> some View {
        // Always the same view, with an empty subtitle when there is nothing to show:
        // switching between the note with and without a subtitle made SwiftUI build the
        // note's editor again, losing its cursor and revealed markup.
        let subtitle = isShown && countedPath == session.path ? counts.map(summary(of:)) ?? "" : ""
        content.navigationSubtitle(Text(subtitle))
            #if os(macOS)
            .background { WindowsMenuTitle(subtitle: subtitle) }
            #endif
    }

    private func summary(of counts: NoteTextCounts) -> String {
        let words = counts.wordCount == 1 ? "1 word" : "\(counts.wordCount.formatted()) words"
        let characters = counts.characterCount == 1 ? "1 character" : "\(counts.characterCount.formatted()) characters"
        return isCompactWidth ? words : "\(words) · \(characters)"
    }
}

/// What a note's counts, or the outline and links beside it, were read from. The path belongs to it: what was read is shown
/// for the path it was read of, so a renamed note, or a copy with the same text, has to be read again.
struct NoteTextSource: Equatable {
    let path: VaultPath
    let text: ExactText
}

/// A note's words and characters as Obsidian's status bar counts them: after the frontmatter,
/// words by Obsidian's own rule (`NoteWordCountRule`), characters as a person sees them (an
/// emoji is one, where Obsidian counts the two halves of its UTF-16 pair).
struct NoteTextCounts: Equatable, Sendable {
    let wordCount: Int
    let characterCount: Int

    /// Counts the text after the frontmatter, without parsing Markdown.
    init(countingBodyOf text: String) {
        let source = text as NSString
        let body = source.substring(from: FrontmatterLocator.length(in: source))
        wordCount = NoteWordCountRule.wordCount(in: body)
        characterCount = body.count
    }
}
