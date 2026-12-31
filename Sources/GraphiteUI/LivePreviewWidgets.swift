/**
 * File: LivePreviewWidgets.swift
 * ------------------------------
 * Layer: UI
 * Description: Live Preview's rendered stand-ins for concealed source: callouts, tables, math, embeds and
 *              lines of images.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.73
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple
import Textual

/// What rendered Live Preview blocks need from the workspace, without depending on it.
struct LivePreviewEnvironment {
    /// Where callouts keep the person's expansion.
    var calloutFoldNote: (store: CalloutFoldStore, notePath: String)? = nil
    /// Whether callouts take Modular CSS Layout's layouts (`CalloutLayout`), while the Icons, Banners and Columns core plugin is on.
    var drawsCalloutLayouts = false
    let root: URL
    let textSize: Double
    /// The vault's fonts, which rendered blocks draw their text and code in.
    var typography = NoteTypography.standard
    /// The vault's Obsidian theme, which rendered blocks draw in; nil for Graphite's look.
    var theme: NoteThemeStyle?
    /// The colors of code blocks inside rendered blocks, such as a callout's.
    var codeColorTheme = CodeColorTheme.obsidian
    /// What the formulas before the block define. In the note being edited a formula of nothing but definitions shows its
    /// source, where it can be found again.
    var formulaDefinitions = FormulaDefinitionReading(showsDefinitions: true)
    let colorsEnabled: Bool
    let paletteHexByName: [String: String]
    /// Changes when files change that cannot be told by name, such as a drawing saved; every embed looks its file up again.
    let drawingVersion: Int
    /// How many times each shown file changed, which an embed of it alone is drawn again for (HUNT-426); nil where
    /// nothing counts them, as in tests.
    var embeddedFileChanges: EmbeddedFileChanges? = nil
    private(set) var resolve: (String, Bool) async -> VaultPath?
    let open: (VaultPath) -> Void
    private(set) var follow: (String, Bool) -> Void
    /// Opens an embedded PDF in the PDF view at a zero-based page, focusing it; without it,
    /// an embed follows a page link to the PDF instead.
    var openPDF: ((VaultPath, Int) -> Void)? = nil
    /// The window's registry of embedded PDFs, which a rendered block's own hosting does
    /// not inherit from the window.
    var embeddedPDFSessions: EmbeddedPDFSessions? = nil
    /// The note's players of videos and recordings, shared with the reading view (`MarkdownSession.mediaPlayers`).
    var mediaPlayers: ReadingMediaPlayers? = nil
    /// Transcribe Recording in the players' menus; nil while Recording Transcripts is off.
    var transcribeRecording: TranscribeRecordingAction? = nil
    /// Nil when the Properties view is turned off: the frontmatter then stays as text.
    let updateProperties: (([NoteProperty]) -> Void)?
    /// Property types assigned in `.obsidian/types.json`, which the frontmatter is read with.
    var declaredPropertyTypes: [String: PropertyType] = [:]
    /// The vault's names, values and tags the Properties panel suggests while they are typed.
    var propertySuggestions: PropertySuggestionLookup? = nil
    /// Renames a property where it is written; false when it cannot.
    var renameProperty: ((String, String) -> Bool)? = nil
    /// Where Add Property asks the Properties panel for a new property's name.
    var propertyEntry: PropertyEntryRequest? = nil
    /// Where the Properties panel leaves what is typed in a field, for a save that lets the note go.
    var blockViews: RenderedBlockViewsOfNote? = nil
    /// The phone's Change and Remove on the icon's and the cover's rows; nil elsewhere.
    var noteAdditions: NoteAdditionActions? = nil
    /// Nil when Bases are turned off: base blocks then show their YAML.
    var baseContext: BaseEmbedContext? = nil
    /// Shows an embedded image full screen, where it can be zoomed.
    var viewImage: ((VaultPath) -> Void)? = nil
    /// Shows an embedded video full screen among the note's pictures and videos (`ReadingImageActions.viewVideo`).
    var viewVideo: ((VaultPath, EmbeddedMediaPlayback) -> Void)? = nil
    /// Adds an embedded image to the photo library; nil where Graphite does not save to it (`ReadingImageActions.saveToPhotos`).
    var saveImageToPhotos: ((VaultPath) -> Void)? = nil
    /// Takes an embedded image out of the note, or deletes its file (`ReadingImageActions.removal`).
    var pictureRemoval: PictureRemovalActions? = nil
    /// Copies an embedded image's name or a link to it, renames it and makes it the cover (`ReadingImageActions.naming`).
    var pictureNaming: PictureNameActions? = nil
    /// Opens a Graphite drawing in the drawing editor; nil when drawings are turned off.
    var editDrawing: ((VaultPath) -> Void)? = nil
    /// Opens the drawing editor over an image; nil when drawings are turned off.
    var drawOnImage: ((VaultPath) -> Void)? = nil
    /// Opens a picture in a tab of its own; nil where there are no tabs.
    var pictureTabOpening: PictureTabOpening? = nil
    /// Opens a link of a block elsewhere than a click does: its right-click menu on the Mac, and ⌘-click.
    var noteLinkOpening: ReadingNoteLinkOpening? = nil
    /// Changes when the index takes in new files, so embeds not found yet look again.
    var indexVersion = 0
    /// Whether the vault's files are not all known yet. Asked in a view's body, which is drawn again once they are.
    var isReadingVault: () -> Bool = { false }
    /// The widest, in points, the note's column shows an embedded image; nil when the
    /// column is as wide as the window. Images are decoded for this width.
    var embeddedImageColumnWidth: CGFloat? = nil

    /// Finds and follows links as one note writes them: a target, and whether it is a Wikilink's.
    struct NoteLinks {
        let resolve: (String, Bool) async -> VaultPath?
        let follow: (String, Bool) -> Void
        var noteLinkOpening: ReadingNoteLinkOpening? = nil
    }

    /// What the blocks of the note at `path`, embedded in this one, are drawn with. Its links are written for where it is:
    /// `![](images/plan.png)` is the picture beside it, and `[[#Heading]]` is a heading of it, not of the note around it.
    /// Its bases are about it as well.
    /// Its formulas know its own definitions, `formulaDefinitions`, and none of this note's.
    func environment(ofNoteEmbeddedAt path: VaultPath, formulaDefinitions: FormulaDefinitionReading = FormulaDefinitionReading()) -> LivePreviewEnvironment {
        var embeddedNoteEnvironment = self
        embeddedNoteEnvironment.formulaDefinitions = formulaDefinitions
        guard let links = linksOfNote?(path) else { return embeddedNoteEnvironment }
        embeddedNoteEnvironment.notePath = path
        embeddedNoteEnvironment.baseContext = baseContext?.context(ofNoteEmbeddedAt: path)
        embeddedNoteEnvironment.resolve = links.resolve
        embeddedNoteEnvironment.noteLinkOpening = links.noteLinkOpening
        embeddedNoteEnvironment.follow = { target, isWiki in
            if target.hasPrefix("#") {
                links.follow(WikiLinkResolver.markdownTarget(for: path, fragment: String(target.dropFirst())), false)
            } else {
                links.follow(target, isWiki)
            }
        }
        return embeddedNoteEnvironment
    }

    /// The version of the file an embed names to draw it for: the changes of files that cannot be told by name and its
    /// own file's. Read in a view's body, its own file's changes draw that view again.
    @MainActor
    func fileVersion(ofEmbedTarget target: String) -> Int {
        drawingVersion + (embeddedFileChanges?.changeCount(ofEmbedTarget: target) ?? 0)
    }

    /// The same for a file found in the vault.
    @MainActor
    func fileVersion(of path: VaultPath) -> Int {
        drawingVersion + (embeddedFileChanges?.changeCount(of: path) ?? 0)
    }

    /// The size an embed's `|width` is drawn at: zoomed with the note's text
    /// (`NoteFontSize.zoomScale`), so ⌘+ and ⌘– grow and shrink its pictures too.
    func shownDisplaySize(of embed: EmbedReference) -> EmbedDisplaySize? {
        embed.displaySize?.scaled(by: NoteFontSize.zoomScale(forTextSize: textSize))
    }

    /// The `|width` to write for a picture dragged to `shownWidth` points: the width it would
    /// have at the default text size, in whole points, at least 1.
    func noteWidth(ofShownWidth shownWidth: Int) -> Int {
        max(1, Int((Double(shownWidth) / NoteFontSize.zoomScale(forTextSize: textSize)).rounded()))
    }

    /// The memory the picture an embed of this note shows takes once decoded; nil until it is found.
    @MainActor func decodedMegabytes(ofPictureIn embed: EmbedReference) -> Double? {
        LivePreviewEmbedImageLocations.foundImage(for: embed, in: root, from: notePath)?.decodedMegabytes
    }
    /// Where the lasso's pictures of an embedded PDF go: this note.
    var lassoNoteDestination: LassoNoteDestination? = nil
    /// The vault's stickers, for an embedded PDF.
    var stickers: StickerCollection? = nil
    /// The Pencil toolbox of the note's side, for an embedded PDF.
    var sidePencilToolbox: PencilToolbox? = nil
    /// Draws community plugins' code blocks, as Obsidian's Live Preview does; nil without
    /// the plugin runtime, which leaves such blocks as code.
    var pluginCodeBlocks: CommunityPluginHost? = nil
    /// Set while plugins are off, so a base of a type a plugin may draw offers to turn them on.
    var pluginsTurnOnOffer: CommunityPluginsTurnOnOffer? = nil
    /// The code block languages plugins draw now.
    var pluginCodeBlockLanguages: Set<String> = []
    /// The note being edited, which plugins draw its blocks for.
    var notePath: VaultPath? = nil
    /// The links of another note of the vault, found and followed from where that note is, for a note embedded in this one.
    var linksOfNote: ((VaultPath) -> NoteLinks)? = nil
    /// Whether the vault keeps Obsidian's "Strict line breaks": a single line break in a
    /// callout or table is then not a line break, as in the reading view.
    var usesStrictLineBreaks = false
    /// Whether the vault is set to "Right-to-left": blocks are laid out from the right, as in the reading view.
    var runsFromRightToLeft = false
    /// The note's text as it is now, which a callout or table reads its footnote numbers,
    /// reference links and tasks from. Call it outside a view's body only, so typing
    /// does not draw the block again.
    var noteText: (() -> String)? = nil
    /// Ticks or unticks the task at a place of the note; nil draws the checkboxes of rendered blocks as pictures.
    var toggleTask: (@MainActor (ReadingTasks.Location) async -> Bool)? = nil
    /// Opens a search for a tag a rendered block links; nil leaves tags as text.
    var tagSearch: ReadingTagSearch? = nil
    /// Remembers what the note's text says about footnotes and callouts for every block that asks.
    var noteSnapshots: NoteReadingSnapshots? = nil
    /// The table just inserted on the phone, whose view edits its first cell once it shows.
    var newTableCellEditing: NewTableCellEditing? = nil
}

/// Reports a rendered block's natural height to the text that reserves it.
///
/// While an embed inside is loading, its placeholder's height is not reported: it would replace the block's remembered
/// height, so the text below would jump up while the embed loads and back down when it appears. The measurement becomes a
/// height again when loading ends, even if the loaded embed is just as tall.
///
/// It is reported once for each source the view shows, also when the height is the same: the properties draw an added row
/// before the note has it, so the height with the row was kept for the text without it, and the text below stood a row too
/// low once the row went, or lay over the panel when it came back.
private struct RenderedBlockHeightReport: ViewModifier {
    let source: String
    let reportHeight: (CGFloat) -> Void

    /// The height, nil while an embed in the block loads, and the source it was measured for.
    private struct Measurement: Equatable {
        let height: CGFloat?
        let source: String
    }

    func body(content: Content) -> some View {
        content.backgroundPreferenceValue(LivePreviewEmbedLoadingKey.self) { isLoadingEmbed in
            Color.clear.tellsNoteWhileUndrawn(isLoadingEmbed).onGeometryChange(for: Measurement.self) { [source] geometry in
                Measurement(height: isLoadingEmbed ? nil : geometry.size.height, source: source)
            } action: { measurement in
                if let height = measurement.height { reportHeight(height) }
            }
        }
    }
}

/// A rendered stand-in for concealed Live Preview source.
struct LivePreviewWidgetView: View {
    let block: LivePreviewBlock
    let environment: LivePreviewEnvironment
    let revealSource: () -> Void
    let reportHeight: (CGFloat) -> Void
    /// How a table's view, or a callout's for its body's tables, edits cells; nil for other blocks.
    var sourceEditing: RenderedBlockSourceEditing? = nil
    /// Where the block starts in the note now; `block.range` says where it was found. Nil once it
    /// is no longer in the note.
    var currentLocation: (@MainActor () -> Int?)? = nil
    @State private var parsedSource = LivePreviewParsedSource()
    @State private var tableEditor = LivePreviewTableEditor()
    @State private var calloutTableEditors = LivePreviewCalloutTableEditors()
    /// What a callout or table reads from the rest of its note; nil until the note is read.
    @State private var noteReading: RenderedBlockNoteReading?
    @Environment(\.renderedBlockMenuContext) private var menuContext

    init(block: LivePreviewBlock, environment: LivePreviewEnvironment, revealSource: @escaping () -> Void,
         reportHeight: @escaping (CGFloat) -> Void, sourceEditing: RenderedBlockSourceEditing? = nil,
         currentLocation: (@MainActor () -> Int?)? = nil) {
        self.block = block
        self.environment = environment
        self.revealSource = revealSource
        self.reportHeight = reportHeight
        self.sourceEditing = sourceEditing
        self.currentLocation = currentLocation
        // A new view starts with what the pane's last reading of the note says about its block,
        // so it is laid out once: without it a callout was laid out a second time in the frame it
        // scrolled in, when the reading came. The reading of the note as it is now still follows
        // once the view is on screen, and the same reading draws nothing again. A view that
        // already exists keeps its own.
        _noteReading = State(initialValue: LivePreviewNoteReadingModifier.readingAtHand(of: block, environment: environment,
                                                                                         currentLocation: currentLocation))
    }

    private var tablePlace: RenderedBlockPlace? {
        noteReading.map { reading in RenderedBlockPlace(reading: reading,
                                                             lineOffsets: RenderedBlockPlace.lineOffsets(of: block.markdown, drawnAs: block.drawnMarkdown)) }
    }

    var body: some View {
        // The vertical stack keeps dividers inside the content horizontal. "Edit Source" is in
        // the block's menu (a long press, or a secondary click on the Mac) rather than a button
        // beside every block, so blocks are as wide as in reading view. It is the way to the
        // source where a tap does something else, as on a base's rows, a plugin's view or a rule.
        VStack(alignment: .leading, spacing: 0) { content.modifier(LaidOutFromItsSide(side: block.kind.side)) }
        .frame(maxWidth: .infinity, alignment: .leading)
        .laidOutFromTheRight(environment.runsFromRightToLeft)
        // The block's view itself carries the "Edit Source" menu (`RenderedBlockEditSourceMenu`).
        .modifier(RenderedBlockAccessibilityActions(block: block, menuContext: menuContext, revealSource: revealSource))
        // The reserved space follows the view's natural height, not the frame it was given.
        .fixedSize(horizontal: false, vertical: true)
        // A table keeps room for its grips and "+" strips as Obsidian's does: above and below
        // it, and beside it in the side margins its block's view reaches into.
        .padding(.vertical, RenderedBlockTableRoom.aboveAndBelow(block) ?? RenderedBlockTableRoom.aroundOtherBlocks)
        .padding(.horizontal, RenderedBlockTableRoom.beside(block))
        .modifier(RenderedBlockHeightReport(source: block.markdown, reportHeight: reportHeight))
        .environment(\.noteBlockViews, environment.blockViews)
        // As high as the host, however high the block has grown: with no least height the frame took the block's own, the
        // host centred it, and a block that grows with an animation (the properties opening) had its first line fly up from
        // the middle of its new height once the text had made room for it.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .modifier(CaretBesidePictures(block: block, sourceEditing: sourceEditing, runsFromRightToLeft: environment.runsFromRightToLeft))
        // The block's menu gives points in this space, the hosting view's own.
        // The menu keeps this: with the view itself in it, which holds the menu, neither was let go, nor the closed note.
        .modifier(RenderedBlockPictureMenu(embedLocation: { [currentLocation, noteText = environment.noteText, length = block.range.length] index, fileNames in
            guard let location = currentLocation?(), let noteText = noteText?() else { return nil }
            return PictureRemoval.location(ofDrawnPicture: index, among: fileNames, inBlock: NSRange(location: location, length: length),
                                           of: noteText as NSString)
        }))
        .coordinateSpace(.named(LivePreviewTableEditor.blockCoordinateSpaceName))
        .modifier(LivePreviewNoteReadingModifier(block: block, environment: environment, currentLocation: currentLocation, noteReading: $noteReading))
    }


    /// Writes a width dragged at the image's corner into the embed, as one edit: the block's
    /// first embed, or, on a line of several pictures, the one starting at `location` in it.
    /// The width dragged is the one shown, zoomed with the text; the note gets it unzoomed.
    private func resizeImage(of embed: EmbedReference, at location: Int? = nil) -> ((Int) -> Void)? {
        sourceEditing.map { [environment] sourceEditing in { shownWidth in
            let width = environment.noteWidth(ofShownWidth: shownWidth)
            sourceEditing.replaceSource(ObjectIdentifier(LivePreviewEmbedView.self)) { source in
                guard let location else { return EmbedWidthEditing.settingWidth(width, ofEmbedOf: embed.target, in: source) }
                return EmbedWidthEditing.settingWidth(width, ofEmbedOf: embed.target, at: location, in: source)
            }
        } }
    }

    /// Writes the view an embedded base's menu chose into this embed's link (`BaseEmbedViewEditing`), as one edit of the note.
    private func chooseBaseView(of embed: EmbedReference) -> ((String) -> Void)? {
        sourceEditing.map { sourceEditing in { viewName in
            sourceEditing.replaceSource(ObjectIdentifier(LivePreviewEmbedView.self)) { source in
                BaseEmbedViewEditing.settingView(viewName, ofEmbedOf: embed.target, in: source)
            }
        } }
    }

    /// A callout drawn as a box, its body's tables edited in place.
    @ViewBuilder private var calloutContent: some View {
        if let located = parsedSource.calloutBlock(from: block.markdown), case .callout(let type, let title, let folding, let bodyBlocks) = located.block {
            LivePreviewCalloutView(type: type, title: title, folding: folding, bodyBlocks: bodyBlocks, bodyLocated: located.body, noteReading: noteReading,
                                  foldOccurrence: noteReading?.calloutOccurrence(atSourceOffset: located.startOffset) ?? 0,
                                  environment: environment, revealSource: revealSource,
                                  tableEditing: calloutTableEditing(of: located))
                .onAppear {
                    guard sourceEditing != nil else { return }
                    let editors = calloutTableEditors
                    menuContext?.itemsAtPoint = { [weak editors] point in editors?.menuItems(at: point) ?? [] }
                    menuContext?.followPointer(over: editors)
                }
        }
    }

    /// A tap on a cell of a table in the callout's body edits it in place, as a table's own; nil
    /// when the callout's cells are not edited in its view or its body holds no table.
    private func calloutTableEditing(of callout: NotePreviewDocument.LocatedBlock) -> LivePreviewCalloutTableEditing? {
        guard let sourceEditing else { return nil }
        let tables = parsedSource.calloutTables(of: callout)
        guard !tables.isEmpty else { return nil }
        return LivePreviewCalloutTableEditing(tables: tables, calloutSource: block.sourceLines, sourceEditing: sourceEditing,
                                              editors: calloutTableEditors, textSize: environment.textSize)
    }

    @ViewBuilder private var content: some View {
        switch block.kind {
        case .frontmatter:
            if let properties = parsedSource.properties(from: block.markdown, declaredTypes: environment.declaredPropertyTypes) {
                PropertiesPanel(properties: properties, update: environment.updateProperties, follow: environment.follow,
                                declaredTypes: environment.declaredPropertyTypes, suggestions: environment.propertySuggestions,
                                // The phone and the iPad draw the cover and the icon above the title (`NotePageHeader`), as the
                                // reading view does.
                                hiddenKeys: environment.noteAdditions == nil ? [] : NotePageLookCache.Look(properties: properties).drawnKeys,
                                rename: environment.renameProperty, entry: environment.propertyEntry, pageLookActions: environment.noteAdditions,
                                // On the phone and the iPad the note's text comes first; the panel opens from its heading.
                                startsFolded: PropertiesPanel.startsFoldedWhileEditing(on: SettingsDevice.current))
                // On the iPhone and the iPad a long press on a property's name lifts it to move it (`PropertyRowReordering`)
                // and a tap opens its menu, rather than the block's Edit Source, which the editor's Source mode keeps.
                // On the Mac a right click on a property opens the property's menu (the row's own), not the block's.
                .onAppear {
                    guard environment.updateProperties != nil else { return }
                    if SettingsDevice.current == .mac { menuContext?.ownsMenuPress = { _ in true } } else { menuContext?.opensMenuOnLongPress = false }
                }
            } else {
                Label("These properties are not valid YAML. Edit the source to fix them.", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(GraphiteChrome.warningText).onTapGesture(perform: revealSource)
            }
        case .table:
            if let sourceEditing {
                // A tap edits the cell under it, in place; "Edit Source" in the menu shows the
                // Markdown, and the menu also adds, moves and removes rows and columns.
                let _ = tableEditor.update(source: block.sourceLines, textSize: environment.textSize, sourceEditing: sourceEditing)
                RenderedMarkdownBlock(markdown: block.drawnMarkdown, environment: environment, place: tablePlace)
                    .environment(\.livePreviewTableEditor, tableEditor)
                    .onAppear {
                        let editor = tableEditor
                        menuContext?.itemsAtPoint = { [weak editor] point in editor?.menuItems(at: point) ?? [] }
                        menuContext?.followPointer(over: editor)
                        // A table just inserted on the phone: its header's first cell, its word selected to type over.
                        if environment.newTableCellEditing?.takeRequest(forTableStartingAt: currentLocation?() ?? block.range.location) == true {
                            editor.beginEditing(TableCellPosition(row: 0, column: 0), caret: .all)
                        }
                    }
            } else {
                RenderedMarkdownBlock(markdown: block.drawnMarkdown, environment: environment, place: tablePlace)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: revealSource)
            }
        case .mathBlock:
            // Centered, as Obsidian shows display math.
            RenderedMarkdownBlock(markdown: block.drawnMarkdown, environment: environment)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(perform: revealSource)
        case .embed(let embed):
            if let video = WebVideo(embed: embed) {
                WebVideoCard(video: video, writtenTitle: embed.title, revealSource: revealSource)
            } else {
                LivePreviewEmbedView(embed: embed, environment: environment, revealSource: revealSource, resizeImage: resizeImage(of: embed),
                                     chooseBaseView: chooseBaseView(of: embed))
                    .modifier(PictureRoom())
            }
        case .imageLine(let pieces):
            LivePreviewImageLineView(pieces: pieces, environment: environment, revealSource: revealSource,
                                     resizeImage: sourceEditing == nil ? nil : { embed in resizeImage(of: embed, at: embed.range.location) })
        case .baseDefinition(let yaml):
            // No tap-to-reveal here: taps belong to the base's rows; "Edit Source" in its menu reveals it.
            BaseCodeBlockView(yaml: yaml, context: environment.baseContext)
        case .horizontalRule:
            ThemedRule(theme: environment.theme).padding(.vertical, 10)
        case .pluginCodeBlock(let language):
            // Taps belong to what the plugin drew; "Edit Source" in its menu reveals the code.
            if let host = environment.pluginCodeBlocks, let notePath = environment.notePath {
                // No first line: the block moves as the note is edited above it, so where it is
                // is looked up in the note whenever the plugin is given it.
                CommunityPluginCodeBlockView(host: host, request: CommunityPluginReadingBlockRequest(
                    kind: .codeBlock(language: language), source: block.markdown, note: notePath, firstLine: nil,
                    lineCount: block.markdown.components(separatedBy: "\n").count + 2), textSize: environment.textSize)
            } else {
                RenderedMarkdownBlock(markdown: "```" + language + "\n" + block.markdown + "\n```", environment: environment)
            }
        case .mermaidDiagram: LivePreviewDiagramView(source: block.markdown, environment: environment, revealSource: revealSource, isTheBlock: true)
        case .webFrame(let frame): LivePreviewWebFrameView(frame: frame, textSize: CGFloat(environment.textSize), revealSource: revealSource)
        // Drawn as the reading view draws it (`HTMLTableSyntax`); its cells are edited as source.
        case .htmlTable: RenderedMarkdownBlock(markdown: block.markdown, environment: environment).contentShape(Rectangle()).onTapGesture(perform: revealSource)
        case .callout:
            calloutContent
        }
    }
}

/// Whether an embed in a rendered block is still loading: a file being read, a base showing
/// its progress placeholder before its rows (`BaseContainerView`), or a diagram being laid
/// out (`LivePreviewDiagramView`).
struct LivePreviewEmbedLoadingKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// A rendered block's source, parsed once per change of the source rather than on every
/// view update: the editor replaces its rendered blocks' views after each save.
/// A reference, so remembering a parse during a view update changes no view state.
@MainActor
private final class LivePreviewParsedSource {
    private var propertiesSource: (markdown: String, declaredTypes: [String: PropertyType])?
    private var parsedProperties: [NoteProperty]?
    private var calloutSource: String?
    private var parsedCalloutBlock: NotePreviewDocument.LocatedBlock?
    private var calloutTablesSource: NotePreviewDocument.LocatedBlock?
    private var parsedCalloutTables: [CalloutTable] = []

    /// The frontmatter's properties, or nil when its YAML is not valid.
    func properties(from markdown: String, declaredTypes: [String: PropertyType]) -> [NoteProperty]? {
        if propertiesSource?.markdown != markdown || propertiesSource?.declaredTypes != declaredTypes {
            let yaml = (try? MarkdownSemantics.parse(markdown))?.frontmatter ?? ""
            parsedProperties = NoteProperties.parse(yaml, declaredTypes: declaredTypes)
            propertiesSource = (markdown, declaredTypes)
        }
        return parsedProperties
    }

    /// The tables of the callout `calloutBlock(from:)` gave, found once per change of the source.
    func calloutTables(of callout: NotePreviewDocument.LocatedBlock) -> [CalloutTable] {
        if calloutTablesSource != callout {
            parsedCalloutTables = CalloutTables.tables(in: callout)
            calloutTablesSource = callout
        }
        return parsedCalloutTables
    }

    func calloutBlock(from markdown: String) -> NotePreviewDocument.LocatedBlock? {
        if calloutSource != markdown {
            // A callout in a list item starts indented past what the block alone would allow.
            parsedCalloutBlock = NotePreviewDocument.locatedBlocks(from: markdown,
                calloutContainerColumn: NotePreviewDocument.calloutContainerColumn(ofCutOutBlock: markdown)).first
            calloutSource = markdown
        }
        return parsedCalloutBlock
    }
}

/// A table, a math block or code, with embedded images resolved against the vault first.
struct RenderedMarkdownBlock: View {
    let markdown: String
    let environment: LivePreviewEnvironment
    /// Where the Markdown is in its note, for the footnote numbers and tasks it holds and the
    /// reference links it uses; nil for Markdown that is not a part of the note.
    var place: RenderedBlockPlace? = nil
    @State private var prepared: PreparedMarkdown?
    /// The `preparationTaskKey` of the last completed preparation. A preparation's own
    /// result can change the key (an unresolved embed starts following the index), which
    /// must not prepare the text again.
    @State private var settledPreparationTaskKey: PreparationTaskKey?

    private struct PreparedMarkdown {
        let sourceKey: SourceKey
        let textKey: TextKey
        let markdown: String
        let hasUnresolvedEmbeds: Bool
    }

    /// The text as last prepared without looking for its embeds: the body shows it first, and the preparation that follows
    /// takes it where there is nothing to look for, instead of reading a big table a second time. Not observed.
    @MainActor private final class TextWithoutEmbeds {
        private var last: (key: TextKey, markdown: String)?

        func markdown(for key: TextKey, preparing prepare: () -> String) -> String {
            if let last, last.key == key { return last.markdown }
            let markdown = prepare()
            last = (key, markdown)
            return markdown
        }
    }
    @State private var textWithoutEmbeds = TextWithoutEmbeds()

    private func preparedWithoutEmbeds() -> String {
        textWithoutEmbeds.markdown(for: textKey) {
            LivePreviewText.prepared(markdown, colorsEnabled: environment.colorsEnabled, paletteHexByName: environment.paletteHexByName,
                                     usesStrictLineBreaks: environment.usesStrictLineBreaks, place: place, formulaDefinitions: environment.formulaDefinitions)
        }
    }

    /// What the prepared text depends on besides the index and the files it shows: the
    /// source, colors, and the palette. The editor keeps this view while they change, so
    /// a preparation made for other text is stale and is not shown.
    private var textKey: TextKey {
        TextKey(markdown: markdown, colorsEnabled: environment.colorsEnabled, usesStrictLineBreaks: environment.usesStrictLineBreaks,
                paletteHexByName: environment.paletteHexByName, placeKey: place?.key ?? "",
                formulaDefinitions: environment.formulaDefinitions)
    }

    /// Compared by value, not by a hash of the text: two texts with equal hashes must not
    /// show each other's preparation. Strings share storage, so a key costs no copy.
    private struct TextKey: Equatable {
        let markdown: String
        let colorsEnabled: Bool
        let usesStrictLineBreaks: Bool
        let paletteHexByName: [String: String]
        let placeKey: String
        let formulaDefinitions: FormulaDefinitionReading
    }

    private struct SourceKey: Equatable {
        let text: TextKey
        /// The note the embeds are found from, which can be moved while it is open.
        let notePath: VaultPath?
        /// `LivePreviewEnvironment.fileVersion(ofEmbedTarget:)` of every embed of the text, added.
        let fileVersion: Int
    }

    private struct PreparationTaskKey: Equatable {
        let source: SourceKey
        /// -1 while the text does not follow the index.
        let indexVersion: Int
    }

    /// Everything the prepared text depends on besides the index. After a file changes, the
    /// text is prepared again, and the earlier preparation, which differs at most in its
    /// images, is shown until then rather than the unprepared text.
    private var sourceKey: SourceKey { SourceKey(text: textKey, notePath: environment.notePath, fileVersion: embeddedFileVersion) }

    /// The changes of the files the text embeds, so that a change elsewhere in the vault prepares nothing again (HUNT-426).
    private var embeddedFileVersion: Int {
        guard let embeddedFileChanges = environment.embeddedFileChanges, LivePreviewText.hasWikiEmbed(markdown) else { return environment.drawingVersion }
        return LivePreviewText.embeds(in: markdown).reduce(environment.drawingVersion) { version, embed in
            version + embeddedFileChanges.changeCount(ofEmbedTarget: embed.target)
        }
    }

    /// An embed not found yet (the vault may still be indexing) is looked up again when
    /// the index changes; a table whose embeds were all found is not prepared again.
    private var preparationTaskKey: PreparationTaskKey {
        let key = sourceKey
        let followsIndex = LivePreviewText.hasWikiEmbed(markdown) && (prepared?.sourceKey != key || prepared?.hasUnresolvedEmbeds == true)
        return PreparationTaskKey(source: key, indexVersion: followsIndex ? environment.indexVersion : -1)
    }

    var body: some View {
        let key = sourceKey
        let currentTextKey = textKey
        let preparedMarkdown = prepared?.textKey == currentTextKey ? prepared?.markdown : nil
        ObsidianMarkdownText(markdown: preparedMarkdown ?? preparedWithoutEmbeds(), root: environment.root,
                             textSize: environment.textSize, navigate: environment.follow,
                             // `follow` scrolls the note to a heading written as `#heading`,
                             // and a heading's anchor is its own anchor.
                             scrollToHeading: { anchor in environment.follow("#" + anchor, true) })
            // The pictures inside a table's or callout's text grow with the note's zoom, as its text does (HUNT-388).
            .environment(\.embeddedImageZoomScale, NoteFontSize.zoomScale(forTextSize: environment.textSize))
            .task(id: preparationTaskKey) {
                guard preparationTaskKey != settledPreparationTaskKey else { return }
                let preparation = LivePreviewText.hasWikiEmbed(markdown)
                    ? await LivePreviewText.preparedResolvingEmbeds(markdown, environment: environment, place: place)
                    : (markdown: preparedWithoutEmbeds(), hasUnresolvedEmbeds: false)
                guard !Task.isCancelled else { return }
                prepared = PreparedMarkdown(sourceKey: key, textKey: currentTextKey, markdown: preparation.markdown,
                                            hasUnresolvedEmbeds: preparation.hasUnresolvedEmbeds)
                settledPreparationTaskKey = preparationTaskKey
            }
    }
}

/// Wikilinks shown as their display text, plus colors and highlights, for rendered blocks.
enum LivePreviewText {
    private static let wikiEmbedPattern = LivePreviewTextPattern.wikiEmbedPattern.compiled()

    /// Whether `markdown` may embed a vault file that `preparedResolvingEmbeds` looks up:
    /// `![[photo.png]]`, or `![](photo.png)`, which needs `](`.
    static func hasWikiEmbed(_ markdown: String) -> Bool { markdown.contains("![[") || (markdown.contains("![") && markdown.contains("](")) }

    /// Also turns `![[image.png|300]]` and `![300](Photos/image.png)` into an image the renderer
    /// can show, as the reading view does: a Markdown image's path was otherwise read as a web
    /// address, and nothing was drawn. `![[recording.mp3]]` becomes a player in the line.
    /// `hasUnresolvedEmbeds` tells whether an embed was not found in the vault.
    @MainActor
    static func preparedResolvingEmbeds(_ markdown: String, environment: LivePreviewEnvironment,
        place: RenderedBlockPlace? = nil) async -> (markdown: String, hasUnresolvedEmbeds: Bool) {
        func prepared(_ text: String) -> String {
            Self.prepared(text, colorsEnabled: environment.colorsEnabled, paletteHexByName: environment.paletteHexByName,
                          usesStrictLineBreaks: environment.usesStrictLineBreaks, place: place, formulaDefinitions: environment.formulaDefinitions)
        }
        guard hasWikiEmbed(markdown) else { return (prepared(markdown), false) }
        var hasUnresolvedEmbeds = false
        let output = NSMutableString(string: markdown)
        // Last first, so the ranges before each replacement stay where they were.
        for embed in embeds(in: markdown).reversed() {
            guard let path = await environment.resolve(embed.target, embed.isWiki) else {
                hasUnresolvedEmbeds = true
                continue
            }
            guard let location = try? path.url(in: environment.root) else { continue }
            var isPicture = DocumentKind(path: path) == .image
            if DocumentKind(path: path) == .pdf { isPicture = await ImageFileService().isEmbeddedDrawingPDF(at: location) }
            guard isPicture else {
                // Any other file, as a PDF in a table cell, is a link to it named by its file, as the reading
                // view writes it: left alone, its source showed with its `!` (HUNT-352). An audio file is a player.
                // In the text of a link, which holds no other, it is the file's name.
                let destination = GraphiteOpenLink.markdownDestination(target: embed.target, isWiki: embed.isWiki)
                let name = ReadingViewBuilder.escapedLabel(path.name)
                let link = EmbedLocator.isInLinkText(embed.range, of: markdown as NSString) ? name : "[\(name)](\(destination))"
                output.replaceCharacters(in: embed.range, with: InlineAudioAttachment.markdown(name: path.name, location: location) ?? link)
                continue
            }
            let imageLocation = PreviewImageFragment.url(for: location, displaySize: embed.displaySize, version: environment.fileVersion(of: path))
            output.replaceCharacters(in: embed.range, with: "![\(ReadingViewBuilder.escapedLabel(path.stem))](\(GraphiteOpenLink.markdownDestination(imageLocation)))")
        }
        return (prepared(output as String), hasUnresolvedEmbeds)
    }

    /// The Wikilink and Markdown embeds of `markdown` outside code, in order.
    static func embeds(in markdown: String) -> [EmbedReference] {
        let source = markdown as NSString
        let codeRanges = MarkdownCodeRanges.rangeSet(in: source)
        let wikiEmbeds = wikiEmbedPattern.matches(in: markdown, range: NSRange(location: 0, length: source.length)).compactMap { match -> EmbedReference? in
            guard !codeRanges.intersects(match.range) else { return nil }
            var target = source.substring(with: match.range(at: 1))
            let label = match.range(at: 2).location == NSNotFound ? nil : source.substring(with: match.range(at: 2))
            // `![[image.png\|300]]` in a table, as Obsidian requires there: the backslash
            // escapes the pipe and is no part of the name, as for links below.
            if label != nil, target.hasSuffix("\\") { target.removeLast() }
            return EmbedReference(target: target, isWiki: true, displaySize: label.flatMap(EmbedDisplaySize.parse(label:)), range: match.range)
        }
        return (wikiEmbeds + EmbedLocator.markdownEmbeds(in: markdown)).sorted { leftEmbed, rightEmbed in leftEmbed.range.location < rightEmbed.range.location }
    }

    private static let wikilinkPattern = LivePreviewTextPattern.wikilinkPattern.compiled()

    /// - Parameters:
    ///   - usesStrictLineBreaks: True leaves the text's line breaks alone, as the callers that
    ///     show a title or a formula want; the vault's setting is what blocks of the note pass.
    ///   - place: Where the text is in its note, which gives its footnote references their
    ///     numbers, its reference links their definitions, and its tasks a checkbox that
    ///     changes the note.
    ///   - formulaDefinitions: What the formulas before the text define, which its own use.
    static func prepared(_ markdown: String, colorsEnabled: Bool, paletteHexByName: [String: String], usesStrictLineBreaks: Bool = true,
                         place: RenderedBlockPlace? = nil,
                         formulaDefinitions: FormulaDefinitionReading = FormulaDefinitionReading(showsDefinitions: true)) -> String {
        var formulaDefinitions = formulaDefinitions
        var text = markdown
        if let place {
            text = place.substitutingFootnoteReferences(in: text)
            text = ReferenceLinkDefinitions.appendingDefinitions(place.reading.referenceDefinitions, neededBy: text)
        }
        let source = text as NSString
        let output = NSMutableString(string: text)
        let codeRanges = MarkdownCodeRanges.rangeSet(in: source)
        for match in wikilinkPattern.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed()
        where !codeRanges.intersects(match.range) {
            var target = source.substring(with: match.range(at: 1))
            let alias = match.range(at: 2).location == NSNotFound ? nil : source.substring(with: match.range(at: 2))
            // `[[Note\|alias]]` in a table: the backslash escapes the pipe.
            if alias != nil, target.hasSuffix("\\") { target.removeLast() }
            // Labelled, escaped and percent-encoded as in reading view, so a backslash at the
            // end of the label or an unbalanced parenthesis in the target keeps the link whole.
            let label = ReadingViewBuilder.wikilinkLabel(target: target, alias: alias)
            output.replaceCharacters(in: match.range, with: "[\(label)](\(GraphiteOpenLink.markdownDestination(target: target)))")
        }
        // Links to a path or heading of the note are followed as in the reading view; an embed or
        // wiki link above was written as one already.
        text = ReadingBlockText.rewritingNoteLinks(in: output as String)
        // The note's own private-use characters are escaped there as in reading view, so
        // they are not read as markers; `ObsidianMarkdownParser` restores them.
        return ReadingBlockText.readingText(text, colorsEnabled: colorsEnabled, paletteHexByName: paletteHexByName,
                                            usesStrictLineBreaks: usesStrictLineBreaks,
                                            formulaDefinitions: &formulaDefinitions, taskLocation: place.map { place in { lineIndex,
                                                status in place.taskLocation(lineIndex: lineIndex, status: status) } })
    }
}

/// An embed resolved against the vault: an image or drawing, video, audio, PDF, or a link.
struct LivePreviewEmbedView: View {
    let embed: EmbedReference
    let environment: LivePreviewEnvironment
    var allowsNoteEmbeds = true
    let revealSource: () -> Void
    /// Writes a width dragged at an image's corner into the embed; nil leaves images as
    /// they are, as in an embedded note.
    var resizeImage: ((Int) -> Void)? = nil
    /// Writes the view chosen from an embedded base's menu into the embed's link; nil where the link cannot be rewritten.
    var chooseBaseView: ((String) -> Void)? = nil
    @Environment(\.displayScale) private var displayScale
    @Environment(\.livePreviewPictureShapes) private var pictureShapes
    @State private var resolution: EmbedResolution = .loading
    /// The `resolutionKey` of the last completed lookup. A lookup's own result changes the
    /// key (a missing embed starts following the index), which must not look it up again.
    @State private var settledResolutionKey: String?

    /// How a picture comes in place of its stand-in: it fades in, where it cut in before. Only its opacity is animated, so
    /// its room is there at once and the text does not move with the fade; and it is the transition's own animation, so a
    /// row of pictures arriving together sets no state and updates the block once. A picture at hand in the first frame
    /// comes with its block and does not fade.
    private static var pictureArrival: AnyTransition {
        .asymmetric(insertion: .opacity.animation(GraphiteMotion.spring(for: .control)), removal: .identity)
    }

    enum EmbedResolution {
        case loading
        case missing
        /// The file is in the vault, but it cannot be shown: a damaged or unsupported image.
        case unreadable(VaultPath)
        /// Decoded off the main thread for the width it is shown at.
        case image(path: VaultPath, image: CGImage, aspectRatio: CGFloat, isEditableDrawing: Bool)
        case video(URL)
        case audio(URL, String)
        case pdf(VaultPath, URL, PDFEmbedOptions)
        /// An embedded note, or the section under one of its headings.
        /// Its formulas know what those above that heading define.
        case note(VaultPath, heading: String?, blocks: [NotePreviewBlock], formulaDefinitions: FormulaDefinitionReading)
        /// An embedded note that has no block or heading named by the embed's subpath.
        case missingSection(VaultPath, subpath: String)
        case file(VaultPath)
    }

    /// An embedded note's content, read off the main thread.
    private enum EmbeddedNotePart: Sendable {
        case blocks([NotePreviewBlock], formulaDefinitions: FormulaDefinitionReading)
        case missingSection
    }

    var body: some View {
        Group {
            switch shownResolution {
            case .loading:
                // Quiet at first, as the reading view's stand-in: most embeds are there before a wheel would help.
                // A picture's has the picture's room, which the text already keeps for it.
                ReadingPicturePlaceholder(aspectRatio: pictureShapes?.aspectRatio(of: embed), displaySize: environment.shownDisplaySize(of: embed))
            case .missing:
                MissingEmbedLabel(target: embed.target).onTapGesture(perform: revealSource).environment(\.isReadingVault, environment.isReadingVault())
            case .unreadable(let path):
                Label("“\(path.name)” cannot be shown. The file may be damaged or in a format that is not supported.", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary).onTapGesture(perform: revealSource)
            case .image(let path, let image, let aspectRatio, let isEditableDrawing):
                // The </> button shows the source.
                EmbeddedImageView(image: image, aspectRatio: aspectRatio,
                                  displayWidth: environment.shownDisplaySize(of: embed).map { size in CGFloat(size.fittedWidth(aspectRatio: aspectRatio)) },
                                  isDrawing: isEditableDrawing,
                                  edit: isEditableDrawing ? environment.editDrawing.map { editDrawing in { editDrawing(path) } } : nil,
                                  view: environment.viewImage.map { viewImage in { viewImage(path) } } ?? revealSource,
                                  drawOnImage: DrawableImages.canDrawOn(path) ? environment.drawOnImage.map { drawOnImage in { drawOnImage(path) } } : nil,
                                  path: path, tabOpening: environment.pictureTabOpening,
                                  resizeWidth: resizeImage, columnWidth: environment.embeddedImageColumnWidth)
                    .transition(Self.pictureArrival)
            case .video(let location):
                EmbeddedMediaPlayer(location: location)
            case .audio(let location, let name):
                EmbeddedAudioPlayer(location: location, name: name)
            case .pdf(let path, let location, let options):
                PDFEmbed(path: path, location: location, options: options, fileVersion: environment.fileVersion(of: path), openInPane: { pageIndex in
                    if let openPDF = environment.openPDF {
                        openPDF(path, pageIndex)
                    } else {
                        environment.follow(WikiLinkResolver.markdownTarget(for: path, fragment: "page=\(pageIndex + 1)"), false)
                    }
                }, follow: { target in environment.follow(target, false) })
                    .environment(\.embeddedFileChanges, environment.embeddedFileChanges)
            case .note(let path, let heading, let blocks, let formulaDefinitions):
                // Drawn like reading view's embedded notes: a link to the note, then its content.
                VStack(alignment: .leading, spacing: 10) {
                    Button { environment.follow(WikiLinkResolver.markdownTarget(for: path, fragment: heading), false) } label: {
                        Label(path.stem + (heading.map { " > " + $0 } ?? ""), systemImage: "doc.text").font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    LivePreviewBlockStack(blocks: blocks,
                                          environment: environment.environment(ofNoteEmbeddedAt: path, formulaDefinitions: formulaDefinitions),
                                          allowsNoteEmbeds: false,
                                          revealSource: revealSource)
                        // Another note's blocks are new views, which look their pictures up from that note.
                        .id(path)
                }
                .padding(.leading, 16)
                .overlay(alignment: .leading) { Rectangle().fill(.tint.opacity(0.6)).frame(width: 3) }
            case .missingSection(let path, let subpath):
                Label(NoteBlocks.missingSectionMessage(subpath: subpath, noteName: path.stem), systemImage: "questionmark.square.dashed")
                    .font(.callout).foregroundStyle(.secondary).onTapGesture(perform: revealSource)
            case .file(let path) where DocumentKind(path: path) == .base:
                BaseFileEmbedView(path: path, viewName: embed.subpath,
                                  context: environment.baseContext, openWithoutContext: environment.open)
                    .environment(\.baseEmbedViewChoice, chooseBaseView.map(BaseEmbedViewChoice.init))
            case .file(let path) where SettingsDevice.current == .phone && DocumentKind(path: path) == .other:
                DocumentCard(path: path, location: try? path.url(in: environment.root)) { environment.open(path) } // No location: no size shown.
            case .file(let path):
                Button { environment.open(path) } label: {
                    Label(path.name, systemImage: "doc.text")
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.pressedFeedback)
            }
        }
        .modifier(LaidOutFromItsSide(side: side))
        // Combined with what the embed inside says, so a base still loading counts too.
        .transformPreference(LivePreviewEmbedLoadingKey.self) { isLoadingEmbed in isLoadingEmbed = isLoadingEmbed || isLoading }
        .task(id: resolutionKey) {
            guard resolutionKey != settledResolutionKey else { return }
            await resolve()
            guard !Task.isCancelled else { return }
            settledResolutionKey = resolutionKey
        }
    }

    /// An embed not found yet (the vault may still be indexing) looks again when the
    /// index changes; one found is not reloaded for every save elsewhere. An image is
    /// decoded again when the width it is shown at changes. A note moved to another folder
    /// can mean another file by the same link.
    private var resolutionKey: String {
        let fileVersion = environment.fileVersion(ofEmbedTarget: embed.target), indexVersion = isMissing ? environment.indexVersion : -1
        return "\(environment.notePath?.rawValue ?? "")-\(embed.target)-\(fileVersion)-\(indexVersion)-\(displayPixelWidth ?? 0)"
    }

    private var displayPixelWidth: Int? {
        EmbeddedImageDisplayWidth.pixelWidth(columnWidth: environment.embeddedImageColumnWidth, displaySize: environment.shownDisplaySize(of: embed),
                                             displayScale: displayScale)
    }

    private var isMissing: Bool {
        if case .missing = resolution { return true }
        return false
    }

    /// What decides the side of what is shown, as for the reading view's blocks (`RenderedBlock.side`).
    private var side: NoteBlockSide {
        switch shownResolution {
        case .note, .missing, .unreadable, .missingSection: .text
        case .file(let path) where DocumentKind(path: path) == .base: .vault
        case .loading, .image, .video, .audio, .pdf, .file: .left
        }
    }

    private var isLoading: Bool {
        if case .loading = shownResolution { return true }
        return false
    }

    /// What the embed shows: the lookup's result, or until the first lookup ends, the
    /// picture it last showed at this width. A view made again for an embed, scrolled back
    /// into view or with the cursor leaving its line, then shows the drawing in its first
    /// frame rather than an empty frame and a progress indicator; the lookup replaces it
    /// if the file has changed.
    private var shownResolution: EmbedResolution {
        guard case .loading = resolution,
              let foundImage = LivePreviewEmbedImageLocations.foundImage(for: embed, in: environment.root, from: environment.notePath),
              let thumbnail = ReadingImageCache.shared.lastThumbnail(for: foundImage.location, kind: .block, displayPixelWidth: displayPixelWidth)
                // After a resize, the picture at its old width stands in until the new one is made.
                ?? ReadingImageCache.shared.latestThumbnail(for: foundImage.location, kind: .block) else {
            return resolution
        }
        return .image(path: foundImage.path, image: thumbnail.image, aspectRatio: thumbnail.aspectRatio, isEditableDrawing: thumbnail.isEditableDrawing)
    }

    private func resolve() async {
        guard let path = await environment.resolve(embed.target, embed.isWiki), let location = try? path.url(in: environment.root) else {
            // A lookup given up as SwiftUI discarded or remade the view says nothing about the file.
            guard !Task.isCancelled else { return }
            LivePreviewEmbedImageLocations.forget(embed, in: environment.root, from: environment.notePath)
            resolution = .missing
            return
        }
        let fileExtension = path.fileExtension
        if DocumentKind.videoFileExtensions.contains(fileExtension) { resolution = .video(location); return }
        if DocumentKind.audioFileExtensions.contains(fileExtension) { resolution = .audio(location, path.name); return }
        let isDrawingPDF = DocumentKind(path: path) == .pdf ? await ImageFileService().isEmbeddedDrawingPDF(at: location) : false
        if DocumentKind(path: path) == .image || isDrawingPDF {
            // Widget views are discarded off screen and after a drawing is saved; the shared
            // cache makes an image again only when its file changed.
            switch await LivePreviewEmbedImageLocations.lookUpPicture(for: embed, path: path, location: location, in: environment.root,
                                                                      from: environment.notePath, displayPixelWidth: displayPixelWidth) {
            case .found(let thumbnail):
                resolution = .image(path: path, image: thumbnail.image, aspectRatio: thumbnail.aspectRatio, isEditableDrawing: thumbnail.isEditableDrawing)
            case .unreadable: resolution = .unreadable(path)
            case .givenUp: return
            }
            return
        }
        LivePreviewEmbedImageLocations.forget(embed, in: environment.root, from: environment.notePath)
        if DocumentKind(path: path) == .pdf {
            resolution = .pdf(path, location, embed.writtenSubpath.map(PDFEmbedOptions.init(fragment:)) ?? PDFEmbedOptions())
            return
        }
        let subpath = embed.subpath
        if DocumentKind(path: path) == .markdown && allowsNoteEmbeds,
           let part = await Task.detached(priority: .userInitiated, operation: { Self.embeddedNotePart(at: location, subpath: subpath) }).value {
            switch part {
            case .blocks(let blocks, let formulaDefinitions):
                resolution = .note(path, heading: subpath, blocks: blocks, formulaDefinitions: formulaDefinitions)
            case .missingSection: resolution = .missingSection(path, subpath: subpath ?? "")
            }
            return
        }
        resolution = .file(path)
    }

    /// The embedded part of a note, read and parsed off the main thread: the coordinated
    /// read waits for a file provider to download a note that is not on the device yet.
    nonisolated private static func embeddedNotePart(at location: URL, subpath: String?) -> EmbeddedNotePart? {
        guard let snapshot = try? AtomicFileWriter().read(location, maximumBytes: NotePreviewDocument.maximumEmbeddedNoteBytes),
              let source = String(data: snapshot.data, encoding: .utf8), let body = try? MarkdownSemantics.parse(source).body else { return nil }
        guard let part = NoteBlocks.locatedEmbeddedPart(of: body, subpath: subpath) else { return .missingSection }
        let macros = NoteFormulaDefinitions(noteText: body as NSString).macros(before: part.location)
        return .blocks(NotePreviewDocument.blocks(from: part.text), formulaDefinitions: FormulaDefinitionReading(macros: macros))
    }
}

/// Where each embedded image was last found, by vault, note and embed, so a rendered embed made
/// again can show its last picture, kept by `ReadingImageCache`, while it looks the file
/// up again. Finding the file waits for the index, so without this every new view of an
/// embed showed a progress indicator for a few frames, even for a drawing on screen a
/// moment before. Past `maximumCount` it starts over, which costs only those frames.
/// The note is part of it, as `![](images/plan.png)` names another picture in a note of another folder.
@MainActor
enum LivePreviewEmbedImageLocations {
    struct FoundImage: Equatable {
        let path: VaultPath
        let location: URL
        /// The memory its decoded pixels take, which the views kept off screen are counted by; nil when it is not known.
        var decodedMegabytes: Double? = nil
    }

    static let maximumCount = 2_000
    private static var foundImages: [String: FoundImage] = [:]

    static func foundImage(for embed: EmbedReference, in root: URL, from note: VaultPath? = nil) -> FoundImage? {
        foundImages[key(for: embed, in: root, from: note)]
    }

    static func remember(_ foundImage: FoundImage, for embed: EmbedReference, in root: URL, from note: VaultPath? = nil) {
        let key = key(for: embed, in: root, from: note)
        if foundImages[key] == nil, foundImages.count >= maximumCount { foundImages.removeAll() }
        foundImages[key] = foundImage
    }

    /// An embed that no longer finds an image, so a new view of it does not show one.
    static func forget(_ embed: EmbedReference, in root: URL, from note: VaultPath? = nil) {
        foundImages[key(for: embed, in: root, from: note)] = nil
    }

    private static func key(for embed: EmbedReference, in root: URL, from note: VaultPath?) -> String {
        "\(root.standardizedFileURL.path)|\(note?.rawValue ?? "")|\(embed.isWiki)|\(embed.target)"
    }

    enum PictureLookup {
        case found(ReadingThumbnail)
        case unreadable
        /// The view's task was cancelled, as SwiftUI discarded or remade the view, before the picture was decoded.
        case givenUp
    }

    /// Decodes the picture an embed's view found and remembers where, for the next view of the embed. A lookup given up
    /// remembers and forgets nothing: forgetting took the picture's place from every other view of the same embed, which
    /// then showed a progress indicator for a few frames (seen 2026-11-19 on an iPhone, where `Pictures.md` embeds one
    /// picture twice and its row of pictures is laid out again as it wraps).
    static func lookUpPicture(for embed: EmbedReference, path: VaultPath, location: URL, in root: URL, from note: VaultPath? = nil,
                              displayPixelWidth: Int?) async -> PictureLookup {
        guard let thumbnail = try? await ReadingImageCache.shared.thumbnail(for: location, kind: .block, displayPixelWidth: displayPixelWidth) else {
            if Task.isCancelled { return .givenUp }
            forget(embed, in: root, from: note)
            return .unreadable
        }
        let decodedMegabytes = Double(thumbnail.image.bytesPerRow * thumbnail.image.height) / 1_000_000
        remember(FoundImage(path: path, location: location, decodedMegabytes: decodedMegabytes), for: embed, in: root, from: note)
        return .found(thumbnail)
    }
}

/// The constant patterns of `LivePreviewText`; `StaticPatternTests` compiles every case.
enum LivePreviewTextPattern: String, StaticPatternSet {
    case wikiEmbedPattern = #"!\[\[([^\]|\n]+)(?:\|([^\]\n]+))?\]\]"#
    case wikilinkPattern = #"(?<!!)\[\[([^\]|\n]+)(?:\|([^\]\n]+))?\]\]"#
}
