/**
 * File: MarkdownPreview.swift
 * ---------------------------
 * Layer: UI
 * Description: The reading view: builds a note's blocks, draws them, and parses their Markdown.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.158
 * Date: 31/12/2026
 */

import SwiftUI
import Combine
import Textual
import AVFoundation
import GraphiteCore
import GraphiteIndex
import GraphiteApple
import MermaidDiagrams

/// Settings that shape how a note reads, gathered so the builder stays independent of views.
struct ReadingConfiguration: Equatable, Sendable {
    /// The widest the reading view's text is, in points, with readable line length on: the
    /// width of Live Preview's text (its 740-point column less the text container's 5-point
    /// padding on each side), so the text stays in place when a note switches between
    /// reading and writing.
    static let readableColumnWidth: CGFloat = 730

    /// Graphite's readable column at `textSize`: 730 points at the default size, grown and
    /// shrunk with the text as the theme's column is, so as many words fit on a line and
    /// the note's pictures, as wide as the column, follow the text when it is zoomed.
    static func readableColumnWidth(forTextSize textSize: Double) -> CGFloat {
        readableColumnWidth * CGFloat(NoteFontSize.zoomScale(forTextSize: textSize))
    }
    /// The least room beside the text: Live Preview's 28-point inset and its 5-point padding.
    static let minimumHorizontalMargin: CGFloat = 33

    var usesReadableLineLength = true
    var usesStrictLineBreaks = false
    /// The vault's "Right-to-left": the note is laid out from the right, but for the blocks whose first letter is not.
    var runsFromRightToLeft = false
    var colorsEnabled = true
    var paletteHexByName: [String: String] = [:]
    var showsProperties = true
    /// Property types assigned in `.obsidian/types.json`, which the properties are read with.
    var declaredPropertyTypes: [String: PropertyType] = [:]
    /// The note's name shown as a large title above its content, or nil.
    var inlineTitle: String?
    var textSize: Double = 17
    /// Changes when files change that cannot be told by name, such as a drawing saved.
    var drawingVersion = 0
    /// How many times each shown file changed when the configuration was made, which an embed of it adds to
    /// `drawingVersion` (HUNT-426).
    var embeddedFileChangeCounts = EmbeddedFileChangeCounts()
    /// Changes when the index takes in new files; a note with links or embeds not found
    /// yet is built again then.
    var indexVersion = 0
    /// Code block languages the vault's community plugins draw; such blocks are drawn by
    /// their plugin instead of shown as code.
    var pluginCodeBlockLanguages: Set<String> = []
    /// Whether community plugins change how notes read (Markdown post-processors); each
    /// run of Markdown is then offered to them.
    var runsPluginPostProcessors = false
    /// Whether Wikilinks no file answers are marked, for a theme's unresolved link color.
    var marksUnresolvedLinks = false
    /// Whether runs of Markdown are divided into Obsidian's sections (paragraphs, lists,
    /// tables, code blocks), as a note exported to PDF is, so a page can end between them.
    var dividesMarkdownIntoSections = false
    /// Whether embeds are drawn the phone's way: a line of two or more pictures and nothing else as a grid
    /// (`PictureRows`), a document Graphite cannot show inside the note as a card with its name, size and Open.
    var usesPhoneEmbeds = false
    /// The PostScript name of the note's text font when it is an installed family, which diagrams are measured
    /// and drawn in; nil for the system font (`NoteTypography.diagramFontPostScriptName`).
    var diagramFontPostScriptName: String?
    /// Whether the note's `banner` property is drawn as a cover above its title (`ReadingCover`).
    var drawsCover = false
    /// Whether the Icons, Banners and Columns core plugin is on: the note's `icon` property is drawn large above its title
    /// (`ReadingPageHeader`) and lines that each link to a note are drawn one per line (`CompactLinkLines`).
    var drawsPageLook = false
    /// The emoji put before links to notes that have one as their icon; none while icons are off.
    var noteIconLinkPrefixes = NoteIconLinkPrefixes.none
    /// What the formulas before the text define, when it is a part of its note, as a slide is.
    var formulaMacros = LaTeXMacros.none

    /// The version of a file in the vault to draw its embed for: the changes of files that cannot be told by name and
    /// its own.
    func fileVersion(of path: VaultPath) -> Int {
        drawingVersion + embeddedFileChangeCounts.changeCount(of: path)
    }

    /// The version of a build that embeds these files: a change of another file of the vault builds nothing again.
    func fileVersion(ofEmbedTargets embedTargets: [String]) -> Int {
        embedTargets.reduce(drawingVersion) { version, target in version + embeddedFileChangeCounts.changeCount(ofEmbedTarget: target) }
    }
}

/// A reading-view block after links are resolved and files located.
indirect enum RenderedBlock: Identifiable, Sendable {
    /// `hiddenKeys` (lowercased) are not shown: the cover's and the icon's, which the page's header draws.
    case properties([NoteProperty], hiddenKeys: Set<String>)
    case markdown(id: Int, text: String)
    case displayMath(id: Int, text: String)
    /// `anchor` is the heading's scroll target: its anchor for the note's first heading with
    /// that anchor, where a link goes, as in Obsidian; a numbered target for a repeated one
    /// (`HeadingScrollRequest.readingScrollTarget`); nil for a heading of an embedded note
    /// and a repeated one in a callout, since scroll targets must be unique.
    case heading(id: Int, level: Int, text: String, anchor: String?)
    case callout(id: Int, type: String, title: String, folding: CalloutFolding, body: [RenderedBlock])
    case video(id: Int, location: URL)
    /// A YouTube video or playlist, drawn as a card that opens it.
    case webVideo(id: Int, video: WebVideo, writtenTitle: String?)
    case audio(id: Int, location: URL, name: String)
    case pdf(id: Int, path: VaultPath, location: URL, options: PDFEmbedOptions)
    case transclusion(id: Int, path: VaultPath, heading: String?, body: [RenderedBlock])
    case base(id: Int, yaml: String)
    case baseFile(id: Int, path: VaultPath, viewName: String?)
    case missingEmbed(id: Int, target: String)
    /// An embedded note that has no block or heading named `subpath`.
    case missingSection(id: Int, path: VaultPath, subpath: String)
    /// An image or drawing on a line of its own.
    case image(id: Int, path: VaultPath, location: URL, displaySize: EmbedDisplaySize?, version: Int)
    /// The note's footnotes, numbered, after its last block.
    case footnotes(id: Int, notes: [RenderedFootnote])
    /// A code block a community plugin draws, such as a Dataview or Tasks query. `note` is
    /// the note the block is written in (an embedded note's own path), and `firstLine` the
    /// zero-based line of its opening fence there, nil when not known.
    case pluginCodeBlock(id: Int, language: String, source: String, note: VaultPath, firstLine: Int?, lineCount: Int)
    /// A run of Markdown offered to plugins' post-processors: `text` is Graphite's own
    /// rendering of it, shown unless a plugin changes the section.
    case pluginSection(id: Int, text: String, request: CommunityPluginReadingBlockRequest)
    /// A ```` ```mermaid ```` block of a type drawn natively, read and laid out.
    case diagram(id: Int, diagram: ReadingDiagram)
    /// A web page in a frame of its own (`<iframe>`), shown live near the screen (`WebFrameBlock`).
    case webFrame(id: Int, frame: WebFrameEmbed)
    /// Pictures on one line, drawn as a grid on the phone (`PictureRows`).
    case pictureRow(id: Int, pictures: [PictureGridPicture])
    /// A file Graphite cannot show inside a note, drawn on the phone as a card that opens it.
    case documentCard(id: Int, path: VaultPath, location: URL)

    var id: String {
        switch self {
        case .properties: "properties"
        case .markdown(let id, _), .displayMath(let id, _), .heading(let id, _, _, _), .callout(let id, _, _, _, _), .video(let id, _),
             .webVideo(let id, _, _), .audio(let id, _, _),
             .pdf(let id, _, _, _), .transclusion(let id, _, _, _), .base(let id, _), .baseFile(let id, _, _), .missingEmbed(let id, _), .missingSection(let id, _, _), .image(let id, _, _, _, _),
             .footnotes(let id, _), .pluginCodeBlock(let id, _, _, _, _, _), .pluginSection(let id, _, _), .diagram(let id, _),
             .webFrame(let id, _), .pictureRow(let id, _), .documentCard(let id, _, _): "block-\(id)"
        }
    }
}

struct RenderedFootnote: Equatable {
    let number: Int
    let text: String
    /// What the footnote's references link to: its number, or for a footnote of an embedded note a number no other
    /// footnote of the view has, so `1` in the embedded note goes to that note's first footnote.
    let linkNumber: Int

    init(number: Int, text: String, embeddedNoteOrdinal: Int = 0) {
        self.number = number; self.text = text
        linkNumber = Self.linkNumber(of: number, embeddedNoteOrdinal: embeddedNoteOrdinal)
    }

    /// More footnotes than a note that can be embedded holds.
    private static let linkNumbersPerEmbeddedNote = 1_000_000

    /// - Parameter embeddedNoteOrdinal: Which embedded note of the view the footnote is in, from 1; 0 for the note itself.
    static func linkNumber(of number: Int, embeddedNoteOrdinal: Int) -> Int { embeddedNoteOrdinal * linkNumbersPerEmbeddedNote + number }

    /// The number shown for a footnote whose references link to `linkNumber`.
    static func number(ofLinkNumber linkNumber: Int) -> Int { linkNumber % linkNumbersPerEmbeddedNote }

    /// Where a footnote's reference links to, and the anchor its row scrolls to.
    static func anchor(for number: Int) -> String { "footnote-\(number)" }
}

/// Image URL fragment keys Graphite adds for the preview only; the note is unchanged.
enum PreviewImageFragment {
    static let widthKey = "graphite-width"
    static let heightKey = "graphite-height"
    static let versionKey = "graphite-version"

    static func url(for location: URL, displaySize: EmbedDisplaySize?, version: Int) -> URL {
        var components = URLComponents(url: location, resolvingAgainstBaseURL: false)
        var fragmentItems = ["\(versionKey)=\(version)"]
        if let displaySize {
            fragmentItems.append("\(widthKey)=\(displaySize.width)")
            if let height = displaySize.height { fragmentItems.append("\(heightKey)=\(height)") }
        }
        components?.fragment = fragmentItems.joined(separator: "&")
        return components?.url ?? location
    }

    static func displaySize(in location: URL) -> EmbedDisplaySize? {
        var valuesByKey: [String: Double] = [:]
        for item in location.fragment?.split(separator: "&") ?? [] {
            let parts = item.split(separator: "=", maxSplits: 1)
            if parts.count == 2, let number = Double(parts[1]) { valuesByKey[String(parts[0])] = number }
        }
        return valuesByKey[widthKey].map { width in EmbedDisplaySize(width: width, height: valuesByKey[heightKey]) }
    }
}

/// The links reading view makes for Wikilinks and note links, `graphite://open?target=…`,
/// and for footnote references, `graphite://open?footnote=…`, which Graphite follows
/// itself instead of handing them to the system.
enum GraphiteOpenLink {
    static let scheme = "graphite"
    private static let host = "open"
    private static let targetKey = "target"
    private static let footnoteKey = "footnote"
    private static let tagKey = "tag"
    private static let zoomedImageKey = "zoom"
    /// Present on a Markdown link's target, which is relative to the note that contains it
    /// and percent-encoded, unlike a Wikilink target.
    private static let markdownLinkKey = "markdown"
    /// Present on a Wikilink no file answers, which a theme colors as unresolved.
    private static let unresolvedKey = "unresolved"

    /// The link's destination marked as unresolved.
    static func markingUnresolved(_ destination: String) -> String {
        destination + (destination.contains("?") ? "&" : "?") + unresolvedKey + "=1"
    }

    static func isUnresolved(_ location: URL) -> Bool {
        URLComponents(url: location, resolvingAgainstBaseURL: false)?.queryItems?.contains { item in item.name == unresolvedKey } == true
    }

    /// The link as a Markdown link destination. URL strings leave `(` and `)` unescaped, and
    /// CommonMark ends a destination at an unbalanced `)`, which note and file names may
    /// contain; percent-encoded, they mean the same URL.
    static func markdownDestination(target: String, isWiki: Bool = true) -> String {
        var components = URLComponents()
        components.scheme = scheme; components.host = host
        components.queryItems = [URLQueryItem(name: targetKey, value: target)] + (isWiki ? [] : [URLQueryItem(name: markdownLinkKey, value: "1")])
        return markdownDestination(components.string ?? "")
    }

    static func markdownDestination(_ location: URL) -> String {
        markdownDestination(location.absoluteString)
    }

    private static func markdownDestination(_ urlString: String) -> String {
        urlString.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
    }

    /// The target of a link made by `markdownDestination(target:isWiki:)`, or by Live Preview
    /// for a Wikilink, and whether it is a Wikilink target.
    static func target(of location: URL) -> (target: String, isWiki: Bool)? {
        guard location.scheme == scheme, let queryItems = URLComponents(url: location, resolvingAgainstBaseURL: false)?.queryItems,
              let target = queryItems.first(where: { item in item.name == targetKey })?.value else { return nil }
        return (target, !queryItems.contains { item in item.name == markdownLinkKey })
    }

    /// The link a footnote reference is shown as, to the footnote numbered `number` in the
    /// list at the end of the note.
    static func footnoteDestination(number: Int) -> String {
        var components = URLComponents()
        components.scheme = scheme; components.host = host
        components.queryItems = [URLQueryItem(name: footnoteKey, value: String(number))]
        return components.string ?? ""
    }

    /// The footnote number of a link made by `footnoteDestination(number:)`.
    static func footnoteNumber(of location: URL) -> Int? {
        guard location.scheme == scheme else { return nil }
        return URLComponents(url: location, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { item in item.name == footnoteKey })?.value.flatMap(Int.init)
    }

    /// The link a `#tag` is shown as, which opens a search for the tag.
    static func tagDestination(name: String) -> String {
        var components = URLComponents()
        components.scheme = scheme; components.host = host
        components.queryItems = [URLQueryItem(name: tagKey, value: name)]
        return components.string ?? ""
    }

    /// The tag name (without `#`) of a link made by `tagDestination(name:)`.
    static func tagName(of location: URL) -> String? {
        guard location.scheme == scheme else { return nil }
        return URLComponents(url: location, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { item in item.name == tagKey })?.value
    }

    /// The link an image of the vault inside text carries, `graphite://open?zoom=<vault path>`,
    /// so a tap or click on it zooms into it: text draws such an image itself, and only its
    /// links take taps.
    static func zoomedImageLink(path: VaultPath) -> URL? {
        var components = URLComponents()
        components.scheme = scheme; components.host = host
        components.queryItems = [URLQueryItem(name: zoomedImageKey, value: path.rawValue)]
        return components.url
    }

    /// The image of a link made by `zoomedImageLink(path:)`.
    static func zoomedImagePath(of location: URL) -> VaultPath? {
        guard location.scheme == scheme, let queryItems = URLComponents(url: location, resolvingAgainstBaseURL: false)?.queryItems,
              let rawPath = queryItems.first(where: { item in item.name == zoomedImageKey })?.value else { return nil }
        return try? VaultPath(rawPath) // A link no vault path can hold zooms into nothing.
    }
}

/// A note's reading-view blocks, and whether any Wikilink embed in its text, its cover or its
/// picture icon could not be found, so the note is built again once the index knows more files.
struct ReadingViewBuild: Sendable {
    let blocks: [RenderedBlock]
    let hasUnresolvedEmbeds: Bool
    /// Where each of the note's own top-level blocks starts in its text.
    var blockLocations: [ReadingBlockLocation] = []
    var foldKeys = ReadingFoldKeys()
    /// The note's cover and icon, found from its `banner` and `icon` properties while they are drawn.
    var pageLook = ReadingPageLook()
    /// The audio files played inside the note's text rather than as blocks.
    var inlineAudioLocations: Set<URL> = []
    /// What the note's own embeds name, whose files' changes build it again (HUNT-426). Embeds inside embedded notes are
    /// not among them: a change of their files builds the open notes again whole (`WorkspaceModel.redrawWhatTheChangesShow`).
    var embedTargets: [String] = []
}

/// The keys the reading view folds by, taken from the note as it is written. A heading's
/// text and a callout's title are rewritten for display (links, highlights, closing
/// hashes), so keys made from the displayed text would differ from the editor's, and a fold made in one view would not show in the others.
struct ReadingFoldKeys: Equatable, Sendable {
    /// The editor's fold key (`NoteFolding`) of each of the note's own headings, by block.
    var headingKeysByBlock: [String: String] = [:]
    /// The title of each callout as written in the note, by block; with its type it makes the
    /// key under which Live Preview remembers the callout's expansion.
    var calloutTitlesByBlock: [String: String] = [:]
    /// Which of the callouts with the same type and title each callout is, by block
    /// (`CalloutFoldKeys.calloutOccurrences`), so opening one leaves the others as they were.
    var calloutOccurrencesByBlock: [String: Int] = [:]
    /// The weight of each column of a multi-column callout whose columns are not all even (`wide-2` to `wide-5`), by block.
    var columnWeightsByBlock: [String: [Int]] = [:]
}

extension EnvironmentValues {
    /// The keys the reading view folds headings and remembers callouts by (`ReadingFoldKeys`).
    @Entry var readingFoldKeys = ReadingFoldKeys()
}

/// Where one of the reading view's top-level blocks starts in the note's text, and for a
/// run of Markdown where each of its lines does, to keep the note's place when it switches
/// between reading and writing.
struct ReadingBlockLocation: Equatable, Sendable {
    let blockIdentifier: String
    /// UTF-16 offsets in the note, frontmatter included.
    let noteOffset: Int
    let lineNoteOffsets: [Int]
    /// Whether the block is text, a heading or a run of Markdown, rather than a picture, a formula or an embed, which
    /// the editor can draw at another size (`NoteViewSpan.isText`).
    var isText = false
}

/// The index answers the reading view's link lookups.
extension VaultIndex: ReadingFileLookup {}

/// An open vault as the reading view builds from it: its folder and its index. Views that
/// build a note away from the reading view (a note's PDF) take it whole, so they need not
/// know the index.
struct ReadingVault {
    let root: URL
    let index: VaultIndex
    /// Reads base files and the vault's property types, so a printed base runs as on screen;
    /// nil prints bases as their names.
    let store: VaultStore?

    /// Nil while no vault is open.
    init?(_ root: URL?, _ index: VaultIndex?, store: VaultStore? = nil) {
        guard let root, let index else { return nil }
        self.root = root
        self.index = index
        self.store = store
    }

    /// The note's reading-view blocks, built off the main actor.
    func build(_ source: String, note: VaultPath, configuration: ReadingConfiguration) async throws -> ReadingViewBuild {
        try await ReadingViewBuilder().build(source: source, note: note, root: root, index: index, configuration: configuration)
    }

    /// The block an embed of `target`, written in `note`, is drawn as, built off the main
    /// actor: what a preview card of a link to `target` shows.
    func embedPreview(of target: String, isWiki: Bool, from note: VaultPath, configuration: ReadingConfiguration) async throws -> RenderedBlock {
        try await ReadingViewBuilder().embedPreview(of: target, isWiki: isWiki, from: note, root: root, index: index, configuration: configuration)
    }
}

/// Builds rendered blocks off the main actor: resolves links against the vault and index,
/// and reads transcluded notes with a size bound. One builder builds one note.
actor ReadingViewBuilder {
    private var nextIdentifier = 0
    private let imageService = ImageFileService()
    /// The note being built; blocks of a note it embeds are built with that note's path.
    private var hostNote: VaultPath?
    /// Whether an embed, the cover or the picture icon names a file not found yet.
    var hasUnresolvedEmbeds = false
    /// The audio files played inside text, whose players the note keeps as it does a block's.
    private var inlineAudioLocations: Set<URL> = []
    /// Heading anchors given to a heading already, so only the first heading with an anchor
    /// is the scroll target of links to it.
    private var registeredHeadingAnchors: Set<String> = []
    /// How many of the note's own headings outside callouts have each anchor so far, which
    /// numbers them as the outline does.
    private var headingOccurrencesByAnchor: [String: Int] = [:]
    /// Above zero while a callout's body is built. The outline does not list headings in
    /// callouts, so they are not numbered.
    private var calloutDepth = 0
    /// How many embedded notes this build has drawn, which tells their footnotes apart.
    private var embeddedNoteCount = 0
    /// What the formulas built so far define, which those after them use: blocks are built in the note's order.
    private var formulaDefinitions = FormulaDefinitionReading()
    /// The written title of each callout built so far, by block (`ReadingFoldKeys`).
    private var calloutTitlesByBlock: [String: String] = [:]
    private var calloutOccurrencesByBlock: [String: Int] = [:]
    /// The column weights of each multi-column callout built so far, by block (`ReadingFoldKeys`).
    var columnWeightsByBlock: [String: [Int]] = [:]
    /// The measurers of the last font diagrams were laid out in, made when a note first has a diagram and made
    /// again only when the font or size changes: reading a font's advances costs more than laying a diagram out.
    private var diagramTypography: DiagramTypography?
    /// The file each link of this build names, nil for one no file answers.
    private var resolvedLinks: [LinkFromFolder: VaultPath?] = [:]
    /// Reads of the index this build made to resolve links, which a test counts.
    private(set) var indexReadCount = 0

    func build(source: String, note: VaultPath, root: URL, index: VaultIndex, configuration: ReadingConfiguration, allowsTransclusion: Bool = true) async throws -> ReadingViewBuild {
        hostNote = note
        if configuration.resolvesEveryWikilink { await resolveWikilinks(in: source, note: note, root: root, index: index) }
        let sourceText = source as NSString
        // Only the frontmatter is parsed here: the body is split into blocks as text, and
        // parsing the whole note with MarkdownSemantics would cost more than the rest of the build.
        let frontmatterLength = FrontmatterLocator.length(in: sourceText)
        var rendered: [RenderedBlock] = []
        let pageLook = (configuration.drawsCover || configuration.drawsPageLook) && frontmatterLength > 0
            ? await pageLook(inFrontmatter: sourceText.substring(to: frontmatterLength), note: note, root: root, index: index, configuration: configuration)
            : ReadingPageLook()
        if configuration.showsProperties, frontmatterLength > 0,
           let frontmatter = try MarkdownSemantics.parse(sourceText.substring(to: frontmatterLength)).frontmatter,
           let properties = NoteProperties.parse(frontmatter, declaredTypes: configuration.declaredPropertyTypes),
           properties.contains(where: { property in !pageLook.drawnPropertyKeys.contains(property.key.lowercased()) }) {
            rendered.append(.properties(properties, hiddenKeys: pageLook.drawnPropertyKeys))
        } else if configuration.showsProperties, let message = ReadingUnreadableProperties.block(inFrontmatter: sourceText.substring(to: frontmatterLength)) {
            rendered.append(message)
        }
        // References become raised numbers that link to the list of footnotes at the end.
        let readableBody = Footnotes.preparedForReadingKeepingOffsets(sourceText.substring(from: frontmatterLength)) { number in
            "[\(number)](\(GraphiteOpenLink.footnoteDestination(number: number)))"
        }
        let taskSource = ReadingTaskSource(noteText: source) { bodyOffset in
            readableBody.offsets.originalOffset(of: bodyOffset).map { offset in offset + frontmatterLength }
        }
        let locatedBlocks = Self.sectioned(NotePreviewDocument.locatedBlocks(from: readableBody.text, pluginCodeBlockLanguages: configuration.pluginCodeBlockLanguages),
                                           for: configuration)
        calloutTitlesByBlock = [:]
        calloutOccurrencesByBlock = [:]
        columnWeightsByBlock = [:]
        formulaDefinitions = FormulaDefinitionReading(macros: configuration.formulaMacros)
        let renderedBody = try await render(locatedBlocks, note: note, root: root, index: index, configuration: configuration,
                                            allowsTransclusion: allowsTransclusion, taskSource: taskSource)
        // Each located block renders as one block, in order.
        var foldKeys = ReadingFoldKeys(headingKeysByBlock: [:], calloutTitlesByBlock: calloutTitlesByBlock,
            calloutOccurrencesByBlock: calloutOccurrencesByBlock, columnWeightsByBlock: columnWeightsByBlock)
        // Each heading is found in the note by where its line starts, and takes the key the
        // editor gives the heading there.
        var editorHeadingKeysByLineStart: [Int: String]?
        for (locatedBlock, renderedBlock) in zip(locatedBlocks, renderedBody) {
            guard case .heading = renderedBlock, let lineStart = taskSource.noteOffset(locatedBlock.startOffset) else { continue }
            let headingKeys = editorHeadingKeysByLineStart ?? NoteFolding.headingKeysByLineStart(in: source)
            editorHeadingKeysByLineStart = headingKeys
            foldKeys.headingKeysByBlock[renderedBlock.id] = headingKeys[lineStart]
        }
        var blockLocations = rendered.map { block in ReadingBlockLocation(blockIdentifier: block.id, noteOffset: 0, lineNoteOffsets: []) }
        for (locatedBlock, renderedBlock) in zip(locatedBlocks, renderedBody) {
            blockLocations.append(Self.location(of: locatedBlock, drawnAs: renderedBlock, in: taskSource, frontmatterLength: frontmatterLength))
        }
        rendered += renderedBody
        if let footnotes = try await footnotesBlock(readableBody.notes, note: note, root: root, index: index, configuration: configuration) {
            rendered.append(footnotes)
        }
        return ReadingViewBuild(blocks: rendered, hasUnresolvedEmbeds: hasUnresolvedEmbeds, blockLocations: blockLocations,
                                foldKeys: foldKeys, pageLook: pageLook,
                                inlineAudioLocations: inlineAudioLocations, embedTargets: Self.embedTargets(in: source))
    }

    /// The list of footnotes under a note, or under an embedded one; nil without any.
    private func footnotesBlock(_ notes: [Footnotes.Note], embeddedNoteOrdinal: Int = 0, note: VaultPath, root: URL, index: VaultIndex,
                                configuration: ReadingConfiguration) async throws -> RenderedBlock? {
        guard !notes.isEmpty else { return nil }
        var renderedNotes: [RenderedFootnote] = []
        for footnote in notes {
            let written = Footnotes.textWithCalloutTitles(footnote.text)
            let text = try await prepared(written, note: note, root: root, index: index, configuration: configuration)
            renderedNotes.append(RenderedFootnote(number: footnote.number, text: text, embeddedNoteOrdinal: embeddedNoteOrdinal))
        }
        return .footnotes(id: identifier(), notes: renderedNotes)
    }

    /// What the note's embeds name, found as Live Preview's tables find theirs: parsing the whole note would cost about as
    /// much as building it.
    private static func embedTargets(in source: String) -> [String] {
        source.contains("![") ? LivePreviewText.embeds(in: source).map(\.target) : []
    }

    /// More than an embedded note has blocks (`NotePreviewDocument.maximumEmbeddedNoteBytes`).
    private static let identifiersPerEmbeddedNote = 10_000_000

    private func identifier() -> Int { nextIdentifier += 1; return nextIdentifier }

    /// Remembers the title and the position among same-titled callouts that a callout block is folded by.
    private func recordFoldKey(of blockIdentifier: String, title: String, atBodyOffset bodyOffset: Int, taskSource: ReadingTaskSource) {
        calloutTitlesByBlock[blockIdentifier] = taskSource.foldKeyPrefix + title
        calloutOccurrencesByBlock[blockIdentifier] = taskSource.calloutOccurrence(ofCalloutAtBodyOffset: bodyOffset)
    }

    /// While plugins change how notes read, runs of Markdown are divided into Obsidian's
    /// sections, so a plugin's change shows in the section it changed and the rest of the
    /// run stays Graphite's; a note exported to PDF is divided likewise, for its page breaks.
    private static func sectioned(_ blocks: [NotePreviewDocument.LocatedBlock], for configuration: ReadingConfiguration) -> [NotePreviewDocument.LocatedBlock] {
        let pictureRowsTakenOut = configuration.usesPhoneEmbeds ? PictureRows.separatingPictureRows(blocks) : blocks
        return configuration.runsPluginPostProcessors || configuration.dividesMarkdownIntoSections
            ? NotePreviewDocument.dividedIntoSections(pictureRowsTakenOut) : pictureRowsTakenOut
    }

    /// - Parameter allowsTransclusion: False exactly for the body of an embedded note, which
    ///   embeds no further notes so notes that embed each other end.
    private func render(_ blocks: [NotePreviewDocument.LocatedBlock], note: VaultPath, root: URL, index: VaultIndex, configuration: ReadingConfiguration,
                        allowsTransclusion: Bool, taskSource: ReadingTaskSource) async throws -> [RenderedBlock] {
        var rendered: [RenderedBlock] = []
        for locatedBlock in blocks {
            switch locatedBlock.block {
            case .markdown(let writtenMarkdown):
                // Lines that each link to a note stand one per line, as Notion's links to pages, while the plugin is on.
                let markdown = configuration.drawsPageLook ? CompactLinkLines.compacted(writtenMarkdown) : writtenMarkdown
                // A reference link whose definition is in another block still finds it.
                let text = try await prepared(ReferenceLinkDefinitions.appendingDefinitions(taskSource.referenceDefinitions, neededBy: markdown), note: note, root: root, index: index, configuration: configuration) { lineIndex, status in
                    guard locatedBlock.lineStartOffsets.indices.contains(lineIndex), let lineStart = taskSource.noteOffset(locatedBlock.lineStartOffsets[lineIndex]) else { return nil }
                    return ReadingTasks.location(ofTaskStartingAt: lineStart, status: status, in: taskSource.noteText)
                }
                if configuration.runsPluginPostProcessors {
                    let request = CommunityPluginReadingBlockRequest(kind: .section, source: writtenMarkdown, note: note,
                                                                     firstLine: taskSource.noteLine(ofBodyOffset: locatedBlock.startOffset),
                                                                     lineCount: max(1, locatedBlock.lineStartOffsets.count))
                    rendered.append(.pluginSection(id: identifier(), text: text, request: request))
                } else {
                    rendered.append(.markdown(id: identifier(), text: text))
                }
            case .heading(let level, let text, let anchor):
                rendered.append(.heading(id: identifier(), level: level, text: try await prepared(text, note: note, root: root, index: index, configuration: configuration),
                                         anchor: allowsTransclusion ? scrollTarget(forHeadingWithAnchor: anchor) : nil))
            case .callout(let type, let title, let folding, _):
                let renderedTitle = try await prepared(title, note: note, root: root, index: index, configuration: configuration)
                calloutDepth += 1
                // Each paragraph, list or quote of a multi-column callout is a column of its own, as in Obsidian.
                let bodyBlocks = CalloutLayout(type: type) == .columns ? NotePreviewDocument.dividedIntoSections(locatedBlock.body) : locatedBlock.body
                let renderedBody = try await render(bodyBlocks, note: note, root: root, index: index, configuration: configuration,
                                                    allowsTransclusion: allowsTransclusion, taskSource: taskSource)
                calloutDepth -= 1
                let calloutBlock = RenderedBlock.callout(id: identifier(), type: type, title: renderedTitle, folding: folding, body: renderedBody)
                recordFoldKey(of: calloutBlock.id, title: title, atBodyOffset: locatedBlock.startOffset, taskSource: taskSource)
                if CalloutLayout(type: type) == .columns { recordColumnWeights(of: calloutBlock.id, columns: bodyBlocks, taskSource: taskSource) }
                rendered.append(calloutBlock)
            case .embed(let embed):
                rendered.append(try await renderEmbed(embed, note: note, root: root, index: index, configuration: configuration, allowsTransclusion: allowsTransclusion))
            case .baseDefinition(let yaml):
                rendered.append(.base(id: identifier(), yaml: yaml))
            case .displayMath(let markdown):
                rendered.append(.displayMath(id: identifier(), text: try await prepared(markdown, note: note, root: root, index: index, configuration: configuration)))
            case .pluginCodeBlock(let language, let source):
                rendered.append(.pluginCodeBlock(id: identifier(), language: language, source: source, note: note,
                                                 firstLine: taskSource.noteLine(ofBodyOffset: locatedBlock.startOffset), lineCount: locatedBlock.lineCount))
            case .mermaidDiagram(let source):
                // A type or a feature not drawn natively yet is the source with a line saying so (`ReadingDiagram.unreadable`).
                rendered.append(.diagram(id: identifier(), diagram: ReadingDiagram(source: source, typography: typography(for: configuration))))
            case .webFrame(let frame):
                rendered.append(.webFrame(id: identifier(), frame: frame))
            case .pictureRow(let embeds): rendered += try await renderPictureRow(embeds, note: note, root: root, index: index, configuration: configuration)
            }
        }
        return rendered
    }

    /// The block an embed of `target` written in `note` is drawn as, on its own.
    func embedPreview(of target: String, isWiki: Bool, from note: VaultPath, root: URL, index: VaultIndex,
                      configuration: ReadingConfiguration) async throws -> RenderedBlock {
        hostNote = note
        let embed = EmbedReference(target: target, isWiki: isWiki, displaySize: nil, range: NSRange(location: 0, length: 0))
        return try await renderEmbed(embed, note: note, root: root, index: index, configuration: configuration, allowsTransclusion: true)
    }

    /// The measurers for diagrams in the note's text font at its size, kept while they stay the same.
    private func typography(for configuration: ReadingConfiguration) -> DiagramTypography {
        let font = DiagramFont(postScriptName: configuration.diagramFontPostScriptName, size: CGFloat(configuration.textSize))
        if let diagramTypography, diagramTypography.font == font { return diagramTypography }
        let typography = DiagramTypography(font: font)
        diagramTypography = typography
        return typography
    }

    /// What a heading of the note itself is scrolled to by: its anchor for the first heading
    /// with that anchor, which links go to; a repeated one outside callouts is numbered as in
    /// the outline, so each scroll target stays unique; nil for a repeated one in a callout.
    private func scrollTarget(forHeadingWithAnchor anchor: String) -> String? {
        let isFirstWithAnchor = registeredHeadingAnchors.insert(anchor).inserted
        guard calloutDepth == 0 else { return isFirstWithAnchor ? anchor : nil }
        let occurrence = headingOccurrencesByAnchor[anchor, default: 0]
        headingOccurrencesByAnchor[anchor] = occurrence + 1
        if occurrence == 0 { return isFirstWithAnchor ? anchor : nil }
        return HeadingScrollRequest.readingScrollTarget(anchor: anchor, occurrence: occurrence)
    }

    private func renderEmbed(_ embed: EmbedReference, note: VaultPath, root: URL, index: VaultIndex, configuration: ReadingConfiguration, allowsTransclusion: Bool) async throws -> RenderedBlock {
        if let video = WebVideo(embed: embed) { return .webVideo(id: identifier(), video: video, writtenTitle: embed.title) }
        guard let path = await resolve(embed.target, isWiki: embed.isWiki, note: note, root: root, index: index),
              let location = try? path.url(in: root) else {
            return .missingEmbed(id: identifier(), target: embed.target)
        }
        let fileExtension = path.fileExtension
        if DocumentKind.videoFileExtensions.contains(fileExtension) { return .video(id: identifier(), location: location) }
        if DocumentKind.audioFileExtensions.contains(fileExtension) { return .audio(id: identifier(), location: location, name: path.name) }
        switch DocumentKind(path: path) {
        case .base:
            return .baseFile(id: identifier(), path: path, viewName: embed.subpath)
        case .pdf where !(await imageService.isEmbeddedDrawingPDF(at: location)):
            let options = embed.writtenSubpath.map(PDFEmbedOptions.init(fragment:)) ?? PDFEmbedOptions()
            return .pdf(id: identifier(), path: path, location: location, options: options)
        case .markdown where allowsTransclusion:
            return try await renderEmbeddedNote(at: path, location: location, subpath: embed.subpath, root: root, index: index, configuration: configuration)
        case .image, .pdf:
            // A PDF reaches here only when it is a Graphite drawing.
            return picture(embed, path: path, location: location, configuration: configuration)
        default:
            if configuration.usesPhoneEmbeds, DocumentKind(path: path) == .other { return .documentCard(id: identifier(), path: path, location: location) }
            let imageMarkdown = embed.isWiki ? "![[\(embed.target)]]" : "![](\(embed.target))"
            return .markdown(id: identifier(), text: try await prepared(imageMarkdown, note: note, root: root, index: index, configuration: configuration))
        }
    }

    /// The Markdown of a picture inside a line, which keeps its room until it is decoded (`VaultPictureRoom`).
    private static func inlinePicture(at location: URL, name: String, displaySize: EmbedDisplaySize?, version: Int) -> String {
        ReadingPictureShapes.shared.read(location)
        let address = PreviewImageFragment.url(for: location, displaySize: displaySize, version: version)
        return "![\(escapedLabel(name))](\(GraphiteOpenLink.markdownDestination(address)))"
    }

    /// A picture's block, with its shape known before its pixels are drawn.
    private func picture(_ embed: EmbedReference, path: VaultPath, location: URL, configuration: ReadingConfiguration) -> RenderedBlock {
        ReadingPictureShapes.shared.read(location)
        return .image(id: identifier(), path: path, location: location, displaySize: embed.displaySize, version: configuration.fileVersion(of: path))
    }

    /// An embedded note, or the heading's section or the block `subpath` names, with the footnotes it refers to under it.
    private func renderEmbeddedNote(at path: VaultPath, location: URL, subpath: String?, root: URL, index: VaultIndex,
                                    configuration: ReadingConfiguration) async throws -> RenderedBlock {
        // The note was found, so a note too large to embed, or one that is not UTF-8 text
        // or cannot be read now, is shown as a link to it rather than as missing.
        guard let snapshot = try? AtomicFileWriter().read(location, maximumBytes: NotePreviewDocument.maximumEmbeddedNoteBytes),
              let transcludedSource = String(data: snapshot.data, encoding: .utf8) else {
            return embeddedNoteLink(to: path, subpath: subpath)
        }
        let transcludedText = transcludedSource as NSString
        let transcludedFrontmatterLength = FrontmatterLocator.length(in: transcludedText)
        let transcludedBody = transcludedText.substring(from: transcludedFrontmatterLength)
        guard let section = NoteBlocks.locatedEmbeddedPart(of: transcludedBody, subpath: subpath) else {
            return .missingSection(id: identifier(), path: path, subpath: subpath ?? "")
        }
        embeddedNoteCount += 1
        let embeddedNoteOrdinal = embeddedNoteCount
        // Its formulas know its own definitions, those above the section too, and the note around it does not.
        let hostDefinitions = formulaDefinitions
        defer { formulaDefinitions = hostDefinitions }
        let sectionLocation = transcludedFrontmatterLength + section.location
        formulaDefinitions = FormulaDefinitionReading(macros: NoteFormulaDefinitions(noteText: transcludedText).macros(before: sectionLocation))
        let readableSection = Footnotes.preparedForReadingKeepingOffsets(embeddedPart: section.text, of: transcludedBody) { number in
            let linkNumber = RenderedFootnote.linkNumber(of: number, embeddedNoteOrdinal: embeddedNoteOrdinal)
            return "[\(number)](\(GraphiteOpenLink.footnoteDestination(number: linkNumber)))"
        }
        // A task of an embedded note is ticked in that note, as in Obsidian.
        let taskSource = ReadingTaskSource(noteText: transcludedSource, foldKeyPrefix: path.rawValue + "#") { sectionOffset in
            readableSection.offsets.originalOffset(of: sectionOffset).map { offset in sectionLocation + offset }
        }
        // Numbers of their own for the embedded note's blocks: another heading in it gave every block below the embed another
        // number, and so another view, and a video playing there began again whenever the embedded note was typed in.
        let embedIdentifier = identifier()
        nextIdentifier = embedIdentifier * Self.identifiersPerEmbeddedNote
        defer { nextIdentifier = embedIdentifier }
        let sectionBlocks = NotePreviewDocument.locatedBlocks(from: readableSection.text, pluginCodeBlockLanguages: configuration.pluginCodeBlockLanguages)
        var body = try await render(Self.sectioned(sectionBlocks, for: configuration), note: path, root: root, index: index, configuration: configuration,
                                    allowsTransclusion: false, taskSource: taskSource)
        if let footnotes = try await footnotesBlock(readableSection.notes, embeddedNoteOrdinal: embeddedNoteOrdinal, note: path, root: root, index: index,
                                                    configuration: configuration) { body.append(footnotes) }
        return .transclusion(id: embedIdentifier, path: path, heading: subpath, body: body)
    }

    /// A line of pictures: one grid block when every picture is in the vault, else each embed
    /// drawn on its own, a missing one saying so.
    private func renderPictureRow(_ embeds: [EmbedReference], note: VaultPath, root: URL, index: VaultIndex,
                                  configuration: ReadingConfiguration) async throws -> [RenderedBlock] {
        var blocks: [RenderedBlock] = []
        for embed in embeds {
            blocks.append(try await renderEmbed(embed, note: note, root: root, index: index, configuration: configuration, allowsTransclusion: false))
        }
        let pictures = blocks.compactMap { block -> PictureGridPicture? in
            guard case .image(_, let path, let location, _, let version) = block else { return nil }
            return PictureGridPicture(path: path, location: location, version: version)
        }
        return pictures.count == blocks.count ? [.pictureRow(id: identifier(), pictures: pictures)] : blocks
    }

    private func embeddedNoteLink(to path: VaultPath, subpath: String?) -> RenderedBlock {
        let label = path.stem + (subpath.map { heading in " > " + heading } ?? "")
        let target = exactTarget(for: path, fragment: subpath)
        return .markdown(id: identifier(), text: "[\(Self.escapedLabel(ReadingMarkers.escaping(label)))](\(GraphiteOpenLink.markdownDestination(target: target.target, isWiki: target.isWiki)))")
    }

    /// A link answers the same from every note in one folder.
    private struct LinkFromFolder: Hashable {
        let target: String
        let isWiki: Bool
        let folder: VaultPath
    }

    func resolve(_ target: String, isWiki: Bool, note: VaultPath, root: URL, index: some ReadingFileLookup) async -> VaultPath? {
        let link = LinkFromFolder(target: target, isWiki: isWiki, folder: note.parent)
        if let knownPath = resolvedLinks[link] { return knownPath }
        var resolvedPath = WikiLinkResolver.existingDirectFile(target: target, source: note, isWiki: isWiki, in: root)
        if resolvedPath == nil {
            indexReadCount += 1
            guard let resolved = try? await index.resolve(target, from: note,
                isWiki: isWiki) else { return nil } // Not known: asked again if the link comes up again.
            resolvedPath = resolved.first
        }
        resolvedLinks.updateValue(resolvedPath, forKey: link)
        return resolvedPath
    }

    /// Answers every wikilink of a note in one read, where a theme marks those no file answers:
    /// a note with hundreds of links read the index once per link, each time it was built.
    private func resolveWikilinks(in source: String, note: VaultPath, root: URL, index: VaultIndex) async {
        guard source.contains("[["),
            let semantics = try? MarkdownSemantics.parse(source) else { return } // Text that cannot be parsed has its links asked about one by one.
        var askedOfIndex: [LinkFromFolder] = []
        for link in semantics.links where link.isWiki && !link.target.hasPrefix("#") {
            let linkFromFolder = LinkFromFolder(target: link.target, isWiki: true, folder: note.parent)
            guard resolvedLinks[linkFromFolder] == nil else { continue }
            if let file = WikiLinkResolver.existingDirectFile(target: link.target, source: note, isWiki: true, in: root) {
                resolvedLinks.updateValue(file, forKey: linkFromFolder)
            } else {
                resolvedLinks.updateValue(nil, forKey: linkFromFolder)
                askedOfIndex.append(linkFromFolder)
            }
        }
        guard !askedOfIndex.isEmpty else { return }
        indexReadCount += 1
        guard let resolved = try? await index.resolve(wikilinks: askedOfIndex.map(\.target), from: note) else { // Not known, as below.
            // Not known: each is asked about on its own when the note's blocks are built.
            for link in askedOfIndex { resolvedLinks[link] = nil }
            return
        }
        for link in askedOfIndex { resolvedLinks.updateValue(resolved[link.target], forKey: link) }
    }

    /// Where the task on a line of a block's text, given by its index, is in the note.
    private typealias TaskLocation = (_ lineIndex: Int, _ status: Unicode.Scalar) -> ReadingTasks.Location?

    /// Rewrites Obsidian links and embeds into standard Markdown the renderer understands.
    /// - Parameter taskLocation: Finds the tasks of `markdown` in the note, so their
    ///   checkboxes can be ticked; nil where the text is not lines of the note.
    /// Where a block of the body starts in the note. A run of Markdown starts at its first written line, as the editor's
    /// paragraph does: the blank line before it is the room between the blocks (`NoteViewSwitchPlacement`).
    static func location(of locatedBlock: NotePreviewDocument.LocatedBlock, drawnAs renderedBlock: RenderedBlock, in taskSource: ReadingTaskSource,
                         frontmatterLength: Int) -> ReadingBlockLocation {
        let startOffset = firstWrittenLineOffset(of: locatedBlock) ?? locatedBlock.startOffset
        return ReadingBlockLocation(blockIdentifier: renderedBlock.id, noteOffset: taskSource.noteOffset(startOffset) ?? frontmatterLength + startOffset,
                                    lineNoteOffsets: locatedBlock.lineStartOffsets.compactMap(taskSource.noteOffset), isText: renderedBlock.isText)
    }

    /// Where the first line with text of a run of Markdown starts in the body, nil for another block, or when its lines
    /// are not known.
    static func firstWrittenLineOffset(of locatedBlock: NotePreviewDocument.LocatedBlock) -> Int? {
        guard case .markdown(let markdown) = locatedBlock.block else { return nil }
        let lines = markdown.components(separatedBy: "\n")
        guard lines.count == locatedBlock.lineStartOffsets.count,
              let lineIndex = lines.firstIndex(where: { line in line.contains { character in !character.isWhitespace } }) else { return nil }
        return locatedBlock.lineStartOffsets[lineIndex]
    }

    private func prepared(_ markdown: String, note: VaultPath, root: URL, index: VaultIndex, configuration: ReadingConfiguration,
                          taskLocation: TaskLocation? = nil) async throws -> String {
        // Wikilinks need `[[`, Markdown embeds `![` and Markdown links `](`; text without any
        // of them needs no link parse, which dominates building a long note.
        guard markdown.contains("[[") || markdown.contains("![") || markdown.contains("](") else {
            return readingText(markdown, configuration: configuration, taskLocation: taskLocation)
        }
        // The note's frontmatter was removed before it was split into blocks, so a block that
        // starts with `---` (a heading, then a rule) has none; parsed as it is, the text up to
        // the next rule would be taken for frontmatter and its links left as text.
        let leadingPadding = FrontmatterLocator.length(in: markdown as NSString) > 0 ? "\n" : ""
        let paddingLength = (leadingPadding as NSString).length
        let semantics = try MarkdownSemantics.parse(leadingPadding + markdown)
        let written = markdown as NSString
        // Of a link around a picture, as in `[![a](a.png)](b.md)`, the address and the picture both change.
        var changes: [(range: NSRange, text: String)] = []
        // A link written over two lines becomes one line, after which the lines no longer
        // have the indices `taskLocation` knows them by.
        var keepsLines = true
        let pageGlyphLinkLocations = await linksWithoutIconInIconLists(semantics.links, in: markdown, paddingLength: paddingLength, note: note,
                                                                       root: root, index: index, configuration: configuration)
        // A link whose place in the text could not be found has an empty range; replacing
        // it would insert a second copy instead of replacing the one written.
        for link in semantics.links.reversed() {
            guard let linkRange = link.length > 0 ? NSRange(location: link.location - paddingLength, length: link.length)
                : Self.writtenImageRange(of: link, at: link.location - paddingLength, in: markdown) else { continue }
            if !link.isWiki, !link.isEmbed {
                if let destinationRange = ReadingBlockText.notePathDestinationRange(of: link, in: written, linkRange: linkRange) {
                    let target = markdownLinkTarget(of: link, in: note)
                    changes.append((destinationRange, GraphiteOpenLink.markdownDestination(target: target.target, isWiki: target.isWiki)))
                }
                continue
            }
            // A link holds no other link: an embed in its text that is no picture is the file's name there.
            let isInLinkText = link.isEmbed && semantics.links.contains { outer in outer.holdsInItsText(link) }
            let replacement: String
            if link.isEmbed, let path = await resolve(link.target, isWiki: link.isWiki, note: note, root: root, index: index), let location = try? path.url(in: root) {
                var isInlineImage = DocumentKind(path: path) == .image
                if DocumentKind(path: path) == .pdf { isInlineImage = await imageService.isEmbeddedDrawingPDF(at: location) }
                if isInlineImage {
                    let displaySize = link.label.flatMap(EmbedDisplaySize.parse(label:))
                    replacement = Self.inlinePicture(at: location, name: path.stem, displaySize: displaySize, version: configuration.fileVersion(of: path))
                } else if let player = InlineAudioAttachment.markdown(name: path.name, location: location) {
                    // A player in the line, as Obsidian has inside text and table cells.
                    inlineAudioLocations.insert(location)
                    replacement = player
                } else if isInLinkText {
                    replacement = Self.escapedLabel(path.name)
                } else {
                    // The path found from this note, which may be an embedded one and is where a
                    // Markdown embed's relative path starts.
                    let fragment = link.target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().first
                        .map { subpath in link.isWiki ? String(subpath) : (subpath.removingPercentEncoding ?? String(subpath)) }
                    let target = exactTarget(for: path, fragment: fragment)
                    replacement = "[\(Self.escapedLabel(path.name))](\(GraphiteOpenLink.markdownDestination(target: target.target, isWiki: target.isWiki)))"
                }
            } else if link.isWiki {
                // An embed the index may not know yet is shown as a link until it does.
                if link.isEmbed { hasUnresolvedEmbeds = true }
                let shownText = Self.wikilinkLabel(target: link.target, alias: link.label)
                let target = linkTarget(of: link, in: note)
                var destination = GraphiteOpenLink.markdownDestination(target: target.target, isWiki: target.isWiki)
                // With a theme, a link no file answers is marked, and drawn in the theme's unresolved color.
                if configuration.marksUnresolvedLinks, !link.isEmbed, !link.target.hasPrefix("#"),
                   await resolve(link.target, isWiki: link.isWiki, note: note, root: root, index: index) == nil {
                    destination = GraphiteOpenLink.markingUnresolved(destination)
                }
                // A link to a note with an icon shows it first, outside the link's text, as Notion shows a link to a page.
                let icon = pageGlyphLinkLocations.contains(linkRange.location) ? pageGlyphPrefix(configuration: configuration)
                    : await iconPrefix(ofLinkTo: link, note: note, root: root, index: index, configuration: configuration)
                replacement = isInLinkText ? shownText : icon + "[\(shownText)](\(destination))"
            } else {
                continue
            }
            if written.substring(with: linkRange).contains("\n") || replacement.contains("\n") { keepsLines = false }
            changes.append((linkRange, replacement))
        }
        return readingText(LinkRewriter.applying(changes, to: markdown), configuration: configuration, taskLocation: keepsLines ? taskLocation : nil)
    }

    /// Where a Markdown image whose range the parser could not give is written, found from where it
    /// starts: in a table cell, `![Photo\|200](a.png)` escapes its pipe, and the parser's columns after
    /// the escape are one short, so the photo stayed its alt text. Nil for anything else.
    private static func writtenImageRange(of link: NoteLink, at location: Int, in markdown: String) -> NSRange? {
        guard link.isEmbed, !link.isWiki, let written = EmbedLocator.embed(at: location + 1, in: markdown as NSString),
              !written.isWiki, written.range.location == location, written.target == link.target else { return nil }
        return written.range
    }

    private func readingText(_ markdown: String, configuration: ReadingConfiguration, taskLocation: TaskLocation? = nil) -> String {
        ReadingBlockText.readingText(markdown, colorsEnabled: configuration.colorsEnabled, paletteHexByName: configuration.paletteHexByName,
                                     usesStrictLineBreaks: configuration.usesStrictLineBreaks, formulaDefinitions: &formulaDefinitions,
                                     taskLocation: taskLocation)
    }

    /// A Markdown link's target for link following, which resolves it from the note being
    /// built. A link in an embedded note is relative to that note, so its path is resolved
    /// here.
    private func markdownLinkTarget(of link: NoteLink, in note: VaultPath) -> (target: String, isWiki: Bool) {
        let target = LinkLocator.markdownLinkTarget(destination: link.target)
        guard let hostNote, note != hostNote else { return (target, false) }
        let parts = target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let fragment = parts.count == 2 ? parts[1] : nil
        guard !parts[0].isEmpty else { return exactTarget(for: note, fragment: fragment) }
        guard let path = try? note.parent.appending(parts[0].removingPercentEncoding ?? parts[0]) else { return (target, false) }
        return exactTarget(for: path, fragment: fragment)
    }

    /// A Wikilink's target as seen from the note being built: `[[#Heading]]` in an embedded
    /// note means that note's heading, not one of the note that embeds it.
    private func linkTarget(of link: NoteLink, in note: VaultPath) -> (target: String, isWiki: Bool) {
        guard link.target.hasPrefix("#"), let hostNote, note != hostNote else { return (link.target, true) }
        return exactTarget(for: note, fragment: String(link.target.dropFirst()))
    }

    /// A target that names exactly `path` when followed from the note being built: a Markdown
    /// link relative to that note's folder, percent-encoded. A Wikilink to `Folder/Note.md`
    /// would first be looked for next to the note, and a `#` in a file name would start a
    /// heading. `fragment` is the heading, block or page, not encoded.
    private func exactTarget(for path: VaultPath, fragment: String?) -> (target: String, isWiki: Bool) {
        let relativePath = path.relativePath(from: (hostNote ?? path).parent)
        let encodedPath = relativePath.split(separator: "/", omittingEmptySubsequences: false)
            .map { component in component.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(component) }
            .joined(separator: "/")
        return (encodedPath + (fragment.map { fragment in "#" + fragment } ?? ""), false)
    }

    /// How Obsidian displays a Wikilink with this target and alias: its alias, "Heading"
    /// for a link to a heading in the same note, "Note > Heading" for another note's
    /// heading. Reading view and Live Preview's rendered blocks both label links with it.
    static func displayText(target: String, alias: String?) -> String {
        if let alias, !alias.isEmpty { return alias }
        return displayedParts(ofTarget: target).joined(separator: " > ")
    }

    /// `displayText(target:alias:)` as the Markdown of a link's text: as written, but for the formulas of a heading, which
    /// are drawn as in the heading itself (`HeadingLinkFormulas`).
    static func wikilinkLabel(target: String, alias: String?) -> String {
        guard target.contains("$"), alias?.isEmpty ?? true else { return escapedLabel(displayText(target: target, alias: alias)) }
        let isInThisNote = target.hasPrefix("#")
        return displayedParts(ofTarget: target).enumerated().map { partIndex, part in
            partIndex == 0 && !isInThisNote ? escapedLabel(part) : headingLabel(part)
        }.joined(separator: " > ")
    }

    /// A heading's text as Markdown that shows it as written, with its formulas left as formulas.
    static func headingLabel(_ headingText: String) -> String {
        let source = headingText as NSString
        var label = ""
        var location = 0
        for formulaRange in HeadingLinkFormulas.ranges(inHeading: headingText) {
            label += escapedLabel(source.substring(with: NSRange(location: location, length: formulaRange.location - location)))
            label += source.substring(with: formulaRange)
            location = NSMaxRange(formulaRange)
        }
        return label + escapedLabel(source.substring(from: location))
    }

    /// The note's name, unless the target is a heading of the same note, and the headings a Wikilink's target names.
    private static func displayedParts(ofTarget target: String) -> [String] {
        let parts = target.split(separator: "#", omittingEmptySubsequences: false).map(String.init)
        let noteName = parts[0].hasSuffix(".md") ? String(parts[0].dropLast(3)) : parts[0]
        // `Note#Parent#Child` is the heading Child under Parent; a block's `^` is not shown.
        let subpath = parts.dropFirst().map { part in part.hasPrefix("^") ? String(part.dropFirst()) : part }.filter { part in !part.isEmpty }
        return [noteName].filter { name in !name.isEmpty } + subpath
    }

    /// Link text shown as written, as Obsidian shows a Wikilink's name or alias: `[[__init__]]` is not a bold "init". A
    /// backslash is escaped too: one before a bracket, or at the end, would otherwise escape the bracket that closes the label.
    static func escapedLabel(_ label: String) -> String {
        guard label.contains(where: { character in "\\[]*_`~=<&$".contains(character) }) else { return label }
        var escaped = ""
        var previousCharacter: Character?
        var remaining = label[...]
        while let character = remaining.popFirst() {
            switch character {
            // As character references: the steps before the Markdown parser look for HTML tags and know no escape.
            case "<": escaped += "&lt;"
            case "&": escaped += "&amp;"
            // An underscore inside a word, as in `IMG_3599`, marks nothing.
            case "_" where Self.isLetterOrNumber(previousCharacter) && Self.isLetterOrNumber(remaining.first): escaped.append(character)
            case "\\", "[", "]", "*", "_", "`", "~", "=", "$": escaped += "\\" + String(character)
            default: escaped.append(character)
            }
            previousCharacter = character
        }
        return escaped
    }

    private static func isLetterOrNumber(_ character: Character?) -> Bool { character.map { known in known.isLetter || known.isNumber } ?? false }
}

/// A heading to scroll to, with a token so the same heading can be requested twice.
struct HeadingScrollRequest: Equatable {
    /// The heading to show; empty for the top of the note.
    let anchor: String
    /// Which of the headings with `anchor` to show, from zero, for notes where several headings read the same.
    var occurrence: Int = 0
    /// Text to show and mark while editing, such as a search match; the reading view
    /// shows the heading above it instead.
    var textRange: NSRange? = nil
    let token = UUID()

    /// The reading-view scroll target of the `occurrence`th heading with `anchor`. An
    /// anchor is one line of text, so the line break keeps a repeated heading's target
    /// apart from every anchor.
    static func readingScrollTarget(anchor: String, occurrence: Int) -> String {
        occurrence == 0 ? anchor : anchor + "\n" + String(occurrence)
    }

    /// The target this request scrolls reading view to: its numbered heading when the note
    /// has it, otherwise the first heading with its anchor.
    func readingScrollTarget(in blocks: [RenderedBlock]) -> String {
        let numberedTarget = Self.readingScrollTarget(anchor: anchor, occurrence: occurrence)
        let hasNumberedTarget = blocks.contains { block in
            if case .heading(_, _, _, let headingAnchor) = block { return headingAnchor == numberedTarget }
            return false
        }
        return hasNumberedTarget ? numberedTarget : Self.readingScrollTarget(forLinkAnchor: anchor, in: blocks)
    }

    /// The reading-view scroll target a `#` link's anchor goes to: the heading with that
    /// anchor, or else the heading whose GitHub slug it is, as tables of contents written
    /// for GitHub link (`[Setup](#2-setup)`), or the one its heading path leads to
    /// (`[[#Chapter 2#Setup]]`). A footnote's anchor stays that footnote.
    static func readingScrollTarget(forLinkAnchor anchor: String, in blocks: [RenderedBlock]) -> String {
        var headingTargets: [String] = []
        var headingLevels: [Int] = []
        // Only headings and footnotes have anchors; `if case` names them without a `default:`
        // that would take in kinds of blocks added later (FR-18).
        for block in blocks {
            if case .heading(_, let level, _, let headingTarget?) = block {
                if headingTarget == anchor { return anchor }
                headingTargets.append(headingTarget)
                headingLevels.append(level)
            } else if case .footnotes(_, let notes) = block,
                      notes.contains(where: { footnote in RenderedFootnote.anchor(for: footnote.linkNumber) == anchor }) {
                return anchor
            }
        }
        // A repeated heading's target is its anchor, a line break and its number.
        let headingAnchors = headingTargets.map { target in String(target.prefix { character in character != "\n" }) }
        // A link spells the heading without the characters a heading link cannot hold (`Step 1: Setup` is `Step 1 Setup`).
        let linkKey = NotePreviewDocument.headingLinkKey(forAnchor: anchor)
        if let keyPosition = headingAnchors.firstIndex(where: { headingAnchor in NotePreviewDocument.headingLinkKey(forAnchor: headingAnchor) == linkKey }) {
            return headingTargets[keyPosition]
        }
        if let slugPosition = HeadingSlug.position(ofSlug: anchor, amongHeadingAnchors: headingAnchors) { return headingTargets[slugPosition] }
        let headings = zip(headingLevels, headingAnchors).map { level, headingAnchor in (level, headingAnchor) }
        let pathPosition = NotePreviewDocument.headingPosition(ofPath: anchor, among: headings)
        return pathPosition.map { position in headingTargets[position] } ?? anchor
    }

    /// The identifier of the note's top-level block that holds a scroll target: the heading's
    /// own block, or the callout or footnotes around it. The reading view's lazy stack finds
    /// only its rows before it has built them, not the targets inside them.
    static func readingRowIdentifier(holding target: String, in blocks: [RenderedBlock]) -> String? {
        blocks.first { block in block.holdsReadingScrollTarget(target) }?.id
    }
}

extension RenderedBlock {
    /// Whether the block is text the editor draws as lines of the same height: a heading or a run of Markdown.
    var isText: Bool {
        switch self {
        case .markdown, .heading: true
        case .properties, .displayMath, .callout, .transclusion, .footnotes, .video, .audio, .pdf, .base, .baseFile, .missingEmbed,
             .missingSection, .image, .pluginCodeBlock, .pluginSection, .diagram, .webFrame, .webVideo, .pictureRow, .documentCard: false
        }
    }

    /// Whether this block is, or contains, the heading or footnote a scroll target names.
    func holdsReadingScrollTarget(_ target: String) -> Bool {
        switch self {
        case .heading(_, _, _, let anchor): anchor == target
        case .callout(_, _, _, _, let body), .transclusion(_, _, _, let body): body.contains { block in block.holdsReadingScrollTarget(target) }
        case .footnotes(_, let notes): notes.contains { footnote in RenderedFootnote.anchor(for: footnote.linkNumber) == target }
        case .properties, .markdown, .displayMath, .video, .audio, .pdf, .base, .baseFile, .missingEmbed, .missingSection, .image,
             .pluginCodeBlock, .pluginSection, .diagram, .webFrame, .webVideo, .pictureRow, .documentCard: false
        }
    }
}

/// What a block of the reading view reported last before the lazy stack let it go (`ReadingPosition.takeBack`).
private struct ReadingLetGoBlock {
    let frame: CGRect
    let roomAbove: CGFloat
    let partFrames: [Int: [Int: ReadingPartFrame]]?
    let partBaselines: [Int: [Int: CGFloat]]?
}

/// A lightweight viewport checkpoint owned by the open note, not by its rendered view. It
/// also follows where the note's blocks are on screen, to tell which character of the note
/// is at the top of the reading view.
@MainActor
final class ReadingPosition {
    var verticalOffset: CGFloat = 0
    /// How far the view is scrolled now. `verticalOffset` is the checkpoint to come back to and
    /// is not recorded while a place is being restored, so it cannot say whether the view is
    /// at its top.
    var shownVerticalOffset: CGFloat = 0
    /// Where the blocks shown start in the note.
    var blockLocations: [ReadingBlockLocation] = [] {
        didSet {
            guard blockLocations != oldValue else { return }
            let identifiers = Set(blockLocations.map(\.blockIdentifier))
            blockFrames = blockFrames.filter { identifier, _ in identifiers.contains(identifier) }
            blockRoomAbove = blockRoomAbove.filter { identifier, _ in identifiers.contains(identifier) }
            partFrames = partFrames.filter { identifier, _ in identifiers.contains(identifier) }
            partBaselines = partBaselines.filter { identifier, _ in identifiers.contains(identifier) }
            blockBaselines = blockBaselines.filter { identifier, _ in identifiers.contains(identifier) }
            letGoBlocks = [:]
        }
    }
    /// Where the visible part of the reading view begins in its own coordinates, below any
    /// bar it scrolls under: where the content's top is when the view is at its top. The
    /// scroll view's top inset does not say it: on the Mac the scroll view runs under the
    /// window's bar while its coordinates start below it, and the inset put the top 52 points
    /// too low.
    var visibleTop: CGFloat = 0
    /// The content's top in the view's coordinates, as last laid out.
    private var contentTop: CGFloat?
    /// The offset and top inset the scroll view last reported.
    private var reportedVerticalOffset: CGFloat?
    private var reportedTopInset: CGFloat?
    /// What changed in the current turn of the main thread, in which SwiftUI reports one layout's geometry.
    private var turnChanges = ReadingGeometryTurnChanges()
    /// What `visibleTop` was before the last turn that learnt another value.
    private var visibleTopBeforeLearning: CGFloat?

    /// The content's top moved: the view is scrolled as far as it is from `visibleTop`. The scroll view's own report of
    /// its offset can lag the content: after a jump to a row 26,073 points down a long note, it reported again with
    /// its old offset of 0 in the same layout as the content's new top, and the note's place read as its top
    /// (ReadingViewStartingPlaceTests). The content's top is reported as the blocks' frames are, so the offset follows
    /// from it, and `visibleTop` is learnt only from a layout in which both the offset and the content's top changed,
    /// or the top inset did.
    func recordContentTop(_ top: CGFloat) {
        if top != contentTop { noteTurnChange { changes in changes.contentTop = true } }
        contentTop = top
        learnVisibleTopIfBothChanged()
    }

    func recordShownVerticalOffset(_ offset: CGFloat, topInset: CGFloat) {
        let insetChanged = reportedTopInset.map { reported in abs(reported - topInset) > 0.5 } ?? true
        if insetChanged || offset != reportedVerticalOffset { noteTurnChange { changes in changes.offset = true } }
        reportedVerticalOffset = offset
        reportedTopInset = topInset
        // A new inset moves the top at once, whatever the content's top does in this layout.
        if insetChanged, let contentTop {
            visibleTop = contentTop + offset
            visibleTopBeforeLearning = nil
        }
        learnVisibleTopIfBothChanged()
    }

    private func learnVisibleTopIfBothChanged() {
        if let contentTop, let reportedVerticalOffset {
            let reportedTop = contentTop + reportedVerticalOffset
            if turnChanges.offset, turnChanges.contentTop {
                learnVisibleTop(reportedTop)
            } else if let visibleTopBeforeLearning, abs(reportedTop - visibleTopBeforeLearning) < 0.5 {
                // The last of the offset or the content's top came a turn later, and the two agree on the top known
                // before: what the turn between them taught was wrong by what the view had scrolled (HUNT-452).
                visibleTop = visibleTopBeforeLearning
                self.visibleTopBeforeLearning = nil
            }
        }
        shownVerticalOffset = contentTop.map { top in visibleTop - top } ?? reportedVerticalOffset ?? 0
    }

    private func learnVisibleTop(_ top: CGFloat) {
        if top != visibleTop, !turnChanges.hasLearntVisibleTop {
            visibleTopBeforeLearning = visibleTop
            turnChanges.hasLearntVisibleTop = true
        }
        visibleTop = top
    }

    private func noteTurnChange(_ change: (inout ReadingGeometryTurnChanges) -> Void) {
        if !turnChanges.offset, !turnChanges.contentTop {
            DispatchQueue.main.async { [weak self] in self?.turnChanges = ReadingGeometryTurnChanges() }
        }
        change(&turnChanges)
    }
    /// Each block's frame in the reading view's coordinates, as last laid out, for the
    /// blocks the lazy stack holds.
    private var blockFrames: [String: CGRect] = [:]
    /// The empty room each block's frame begins with: a heading's space above it, which is no part of its text.
    private var blockRoomAbove: [String: CGFloat] = [:]
    /// The order the frames were last reported in. A block on screen reports at every scroll
    /// step; one the lazy stack let go without a word keeps an old frame and an old number.
    private var blockReportNumbers: [String: Int] = [:]
    private var lastReportNumber = 0
    /// What the blocks the lazy stack let go last reported, until they report again (`takeBack`).
    private var letGoBlocks: [String: ReadingLetGoBlock] = [:]

    func record(_ frame: CGRect, roomAbove: CGFloat = 0, ofBlock identifier: String) {
        blockFrames[identifier] = frame
        blockRoomAbove[identifier] = roomAbove
        lastReportNumber += 1
        blockReportNumbers[identifier] = lastReportNumber
        letGoBlocks[identifier] = nil
        rememberPlaceAfterThisTurn()
    }

    func forget(_ identifier: String) {
        let hadBlocks = hasLaidOutBlocks
        letGoBlocks[identifier] = blockFrames[identifier].map { frame in
            ReadingLetGoBlock(frame: frame, roomAbove: blockRoomAbove[identifier] ?? 0, partFrames: partFrames[identifier],
                              partBaselines: partBaselines[identifier])
        }
        blockFrames[identifier] = nil
        blockRoomAbove[identifier] = nil
        partFrames[identifier] = nil
        partBaselines[identifier] = nil
        blockReportNumbers[identifier] = nil
        if hadBlocks, !hasLaidOutBlocks { blocksLoss.lostTheLastBlock() }
    }

    /// Tells the view that no block is on screen any more (`ReadingBelowTheText`).
    let blocksLoss = ReadingBlocksLoss()

    /// A block let go is shown again. The stack can keep its view meanwhile, and a view back at the very place it had
    /// reports nothing, as its frame did not change: after a jump to the next heading and back with Reduce Motion, the
    /// heading at the top had no frame, and the note's place was the paragraph under it (HUNT-1191). What it reported
    /// last holds until it reports.
    func takeBack(_ identifier: String) {
        guard let block = letGoBlocks[identifier] else { return }
        record(block.frame, roomAbove: block.roomAbove, ofBlock: identifier)
        partFrames[identifier] = partFrames[identifier] ?? block.partFrames
        partBaselines[identifier] = partBaselines[identifier] ?? block.partBaselines
    }

    /// The note's character at the top of the reading view: the first line of the block
    /// there, or for a run of Markdown the line as far down it as the view has scrolled.
    /// Nil at the very top, with the note's first block there, or before any block was
    /// laid out.
    func topLocation() -> Int? {
        let location = blockLocationAtTop()
        return location == 0 ? nil : location
    }

    /// Whether the reading view has laid out blocks to tell where it is: then a nil
    /// `topLocation()` is the very top, not a place unknown.
    var hasLaidOutBlocks: Bool { !blockFrames.isEmpty }

    private func blockLocationAtTop() -> Int? {
        let shownBlocks = blockLocations.compactMap { location in blockFrames[location.blockIdentifier].map { frame in (location, frame) } }
            .filter { _, frame in frame.maxY > visibleTop + 1 }
        // One block lies across the top edge. A block let go after a jump can keep a frame
        // across it too, from where the view was then: the one that reported last is on screen.
        let acrossTheTop = shownBlocks.filter { _, frame in frame.minY <= visibleTop + 1 }
            .max { first, second in (blockReportNumbers[first.0.blockIdentifier] ?? 0) < (blockReportNumbers[second.0.blockIdentifier] ?? 0) }
        // The offset the view reports can lag a jump: a row brought to the top far down the note
        // still read as the top, and the editor went back to the note's first line. A block other
        // than the first across the top edge says the view is down the note whatever the offset.
        let isFirstBlockOrNone = acrossTheTop.map { location, _ in location.blockIdentifier == blockLocations.first?.blockIdentifier } ?? true
        guard max(verticalOffset, shownVerticalOffset) > 1 || !isFirstBlockOrNone else { return nil }
        guard let (location, frame) = acrossTheTop ?? shownBlocks.min(by: { first, second in first.1.minY < second.1.minY }) else { return nil }
        let hiddenHeight = visibleTop - frame.minY
        guard hiddenHeight > 0, !location.lineNoteOffsets.isEmpty, frame.height > 0 else { return location.noteOffset }
        let lineIndex = min(Int(Double(hiddenHeight / frame.height) * Double(location.lineNoteOffsets.count)), location.lineNoteOffsets.count - 1)
        return location.lineNoteOffsets[lineIndex]
    }

    /// The block to show at the top for a character of the note, and how far down the
    /// block that character is, from 0 to 1.
    func block(containing noteLocation: Int) -> (identifier: String, fractionDown: Double)? {
        guard let location = blockLocations.last(where: { location in location.noteOffset <= noteLocation }) ?? blockLocations.first else { return nil }
        guard !location.lineNoteOffsets.isEmpty, let lineIndex = location.lineNoteOffsets.lastIndex(where: { offset in offset <= noteLocation }) else {
            return (location.blockIdentifier, 0)
        }
        return (location.blockIdentifier, Double(lineIndex) / Double(location.lineNoteOffsets.count))
    }

    func frame(ofBlock identifier: String) -> CGRect? { blockFrames[identifier] }

    /// The text at the top of the view, as last laid out, for when the view is made again.
    private(set) var placeLeft: ReadingPlaceLeft?
    /// The way back to it, while the view made again is on it.
    private(set) var comeback: ReadingReturn?

    private var isRememberingPlace = false

    /// Notes what is at the top once the layout has told of all the blocks and of the view: each block on screen reports at
    /// every scroll step, and one whose picture has loaded does without a scroll.
    private func rememberPlaceAfterThisTurn() {
        guard !isRememberingPlace else { return }
        isRememberingPlace = true
        DispatchQueue.main.async { [weak self] in
            self?.isRememberingPlace = false
            self?.rememberPlace()
        }
    }

    /// Not while the view goes back to the place.
    private func rememberPlace() {
        guard comeback == nil else { return }
        var across: (identifier: String, frame: CGRect)?
        var below: (identifier: String, frame: CGRect)?
        for (identifier, frame) in blockFrames where frame.maxY > visibleTop + 1 {
            if frame.minY <= visibleTop + 1 {
                // As in `blockLocationAtTop`: of two across the top edge, the one that reported last is on screen.
                if (blockReportNumbers[identifier] ?? 0) > (across.flatMap { across in blockReportNumbers[across.identifier] } ?? -1) { across = (identifier, frame) }
            } else if frame.minY < below?.frame.minY ?? .infinity {
                below = (identifier, frame)
            }
        }
        guard let (identifier, frame) = across ?? below else { return }
        placeLeft = ReadingPlaceLeft(blockIdentifier: identifier, distanceBelowTop: frame.minY - visibleTop, blockHeight: frame.height)
    }

    /// Starts the way back to the text that was at the top, false when `blocks`, the ones shown now, have it no more. What
    /// the view before told of its blocks no longer holds.
    func beginComeback(showing blocks: some Sequence<String>) -> Bool {
        guard let placeLeft, blocks.contains(placeLeft.blockIdentifier) else { return false }
        comeback = ReadingReturn(place: placeLeft)
        blockFrames = [:]
        blockReportNumbers = [:]
        letGoBlocks = [:]
        return true
    }

    /// The next step back, nil when the view is on no way back.
    func nextStepBack(verticalOffset: CGFloat, maximumVerticalOffset: CGFloat, viewHeight: CGFloat) -> (block: String, step: ReadingReturn.Step)? {
        guard var comeback else { return nil }
        let block = comeback.place.blockIdentifier
        let step = comeback.nextStep(blockFrame: blockFrames[block], visibleTop: visibleTop, verticalOffset: verticalOffset,
                                     maximumVerticalOffset: maximumVerticalOffset, viewHeight: viewHeight)
        self.comeback = step == .arrived ? nil : comeback
        return (block, step)
    }

    /// The view goes elsewhere: a scroll by hand, or a place of its own.
    func endComeback() { comeback = nil }

    /// Where the text at the top is in `build`, when the note changed above it; nil when the view stays as it is.
    func placeKept(from oldText: String, in build: ReadingBlocksCache.Build) -> ReadingPlaceLeft? {
        guard shownVerticalOffset > 1 else { return nil }
        return (comeback?.place ?? placeLeft)?.place(afterChangeFrom: oldText, blockLocations, to: build.key.source, build.blockLocations)
    }

    /// Starts the way back to the text that was at the top, in a view that stays.
    func beginComeback(to place: ReadingPlaceLeft) {
        placeLeft = place
        comeback = ReadingReturn(place: place)
    }

    /// Ends it, with the place as it stands now.
    func finishComeback() {
        comeback = nil
        rememberPlaceAfterThisTurn()
    }

    /// Where a jump to a block from far off starts its scroll, nil for a block near enough to scroll to from where the
    /// view is, or while it is unknown where that is.
    func approach(toBlock identifier: String) -> ReadingJumpApproach? {
        guard hasLaidOutBlocks, visibleHeight > 0,
              let target = blockLocations.first(where: { location in location.blockIdentifier == identifier }) else { return nil }
        // Every block the stack holds reports at each scroll step. One that did not in the last step was let go, and its
        // frame is from where the view was then: a jump to a heading 14,000 points up took it for one near by.
        let isHeld = (blockReportNumbers[identifier] ?? 0) > lastReportNumber - blockFrames.count
        if isHeld, let frame = blockFrames[identifier],
           abs(frame.minY - visibleTop) < visibleHeight * ReadingJumpApproach.nearestInScreens { return nil }
        return target.noteOffset > (topLocation() ?? 0) ? .fromAbove : .fromBelow
    }

    /// The height of the part of the view below `visibleTop`.
    var visibleHeight: CGFloat = 0
    /// The parts of each run of Markdown (its paragraphs, lists and their items, tables), by the line of the run each
    /// starts at and by the part's identity, as a list and its first item start at the same line, with their frames
    /// in the block's own coordinates. Not by the note's character: a part reports again only when its frame changes,
    /// and text added above the block moves every character in it and no frame (HUNT-1842).
    private var partFrames: [String: [Int: [Int: ReadingPartFrame]]] = [:]
    /// Where each part's first baseline is in the block's coordinates, by block, character and identity.
    private var partBaselines: [String: [Int: [Int: CGFloat]]] = [:]
    /// The distance from each block's top to its first baseline.
    private var blockBaselines: [String: CGFloat] = [:]
    /// The coordinate space each block sets around itself, in which its first baseline is measured.
    nonisolated static let blockCoordinateSpaceName = "GraphiteReadingBlock"

    /// The coordinate space a run of Markdown sets around its text, in which its parts report their frames.
    static let partCoordinateSpaceName = "GraphiteReadingBlockParts"

    func record(_ frame: CGRect?, drawsLinesOfText: Bool, ofPart partIdentity: Int, startingAtLine startLine: Int, inBlock identifier: String) {
        partFrames[identifier, default: [:]][startLine, default: [:]][partIdentity] = frame.map { frame in
            ReadingPartFrame(frame: frame, drawsLinesOfText: drawsLinesOfText)
        }
        if frame == nil { partBaselines[identifier]?[startLine]?[partIdentity] = nil }
    }

    func recordFirstBaseline(_ baseline: CGFloat, ofPart partIdentity: Int, startingAtLine startLine: Int, inBlock identifier: String) {
        partBaselines[identifier, default: [:]][startLine, default: [:]][partIdentity] = baseline
    }

    func recordFirstBaseline(_ firstBaseline: CGFloat, ofBlock identifier: String) {
        blockBaselines[identifier] = firstBaseline
    }

    /// Where the parts of the run of Markdown `identifier`, whose text is `text`, report their frames, nil when the
    /// text's lines are not the note's lines the block knows, as they must be to tell where a part starts in the note.
    func partFrameReceiver(forBlock identifier: String, text: String) -> TextBlockFrameReceiver? {
        guard let location = blockLocations.first(where: { location in location.blockIdentifier == identifier }),
              location.lineNoteOffsets.count == ObsidianMarkdownParser.lineCount(of: text) else { return nil }
        return TextBlockFrameReceiver(identifier: identifier, coordinateSpaceName: Self.partCoordinateSpaceName) { [weak self] startLine, partIdentity, change in
            switch change {
            case .frame(let frame, let drawsLinesOfText):
                self?.record(frame, drawsLinesOfText: drawsLinesOfText, ofPart: partIdentity, startingAtLine: startLine, inBlock: identifier)
            case .firstBaseline(let baseline): self?.recordFirstBaseline(baseline, ofPart: partIdentity, startingAtLine: startLine, inBlock: identifier)
            }
        }
    }

    /// The blocks laid out, and the parts of their text, as runs of the note from the visible top
    /// (`NoteViewSwitchPlacement`).
    func shownSpans() -> [NoteViewSpan] {
        blockLocations.flatMap { location -> [NoteViewSpan] in
            guard let frame = blockFrames[location.blockIdentifier] else { return [] }
            // A run of Markdown by its parts, when they told where they are: the run as a whole would join its paragraphs.
            guard let parts = partFrames[location.blockIdentifier],
                  parts.values.contains(where: { framesByIdentity in !framesByIdentity.isEmpty }) else {
                // From the block's text on: a heading whose room above it is under the top edge is whole, and the one read.
                let roomAbove = blockRoomAbove[location.blockIdentifier] ?? 0
                let firstBaseline = location.isText ? blockBaselines[location.blockIdentifier].map { baseline in Double(baseline - roomAbove) } : nil
                return [NoteViewSpan(location: location.noteOffset, top: frame.minY + roomAbove - visibleTop, bottom: frame.maxY - visibleTop,
                                     isText: location.isText, firstBaseline: firstBaseline)]
            }
            return partSpans(of: parts, baselines: partBaselines[location.blockIdentifier] ?? [:], lineNoteOffsets: location.lineNoteOffsets,
                             blockTop: frame.minY)
        }
    }

    /// A run of Markdown's parts as spans: at each character the innermost part starting there, a list's first item
    /// rather than the list, each ending where the next begins. A list of one item is as tall as the item's text, and
    /// says the bullet's baseline is its first one: of two as tall as each other the narrower is the text.
    private func partSpans(of parts: [Int: [Int: ReadingPartFrame]], baselines: [Int: [Int: CGFloat]], lineNoteOffsets: [Int],
                           blockTop: CGFloat) -> [NoteViewSpan] {
        let innermost = parts.compactMap { startLine, framesByIdentity -> (startLine: Int, identity: Int, part: ReadingPartFrame)? in
            // A line the block had before it was edited.
            guard lineNoteOffsets.indices.contains(startLine - 1) else { return nil }
            return framesByIdentity.min { first, second in
                let tallerBy = first.value.frame.height - second.value.frame.height
                return abs(tallerBy) < 0.5 ? first.value.frame.width < second.value.frame.width : tallerBy < 0
            }.map { identity, part in (startLine, identity, part) }
        }.sorted { first, second in first.startLine < second.startLine }
        return innermost.enumerated().map { index, entry in
            let frame = entry.part.frame
            let nextTop = index + 1 < innermost.count ? innermost[index + 1].part.frame.minY : .infinity
            let bottom = nextTop > frame.minY ? min(frame.maxY, nextTop) : frame.maxY
            let isText = entry.part.drawsLinesOfText
            return NoteViewSpan(location: lineNoteOffsets[entry.startLine - 1], top: blockTop + frame.minY - visibleTop,
                                bottom: blockTop + bottom - visibleTop, isText: isText,
                                firstBaseline: isText ? baselines[entry.startLine]?[entry.identity].map { baseline in Double(baseline - frame.minY) } : nil)
        }
    }

    /// What the reading view shows, for the editor the note switches to, nil before any block was laid out.
    func switchSnapshot() -> NoteViewSwitchSnapshot? {
        guard hasLaidOutBlocks else { return nil }
        // Scrolled down a first block that starts the note, `topLocation()` is nil too: a long paragraph, or the title or
        // the cover above it.
        return NoteViewSwitchSnapshot(spans: shownSpans(), visibleHeight: visibleHeight, isAtTop: topLocation() == nil && shownVerticalOffset <= 1)
    }
}

/// Whether the scroll view's offset and the content's top changed in the current turn of the main thread.
struct ReadingGeometryTurnChanges {
    var offset = false
    var contentTop = false
    /// Whether another `visibleTop` was learnt in this turn.
    var hasLearntVisibleTop = false
}

/// Where a part of a run of Markdown is drawn in its block, and whether it is lines of text (`NoteViewSpan.isText`).
struct ReadingPartFrame: Equatable {
    let frame: CGRect
    let drawsLinesOfText: Bool
}

/// The reading view's scroll view, in whose coordinates blocks report their frames.
enum ReadingCoordinateSpace {
    static let name = "GraphiteReadingView"
}

private struct ReadingViewport: Equatable {
    let verticalOffset: CGFloat
    let maximumVerticalOffset: CGFloat
    let topInset: CGFloat
    var height: CGFloat = 0
    var width: CGFloat = 0
}


/// The side a jump to a row far off comes from, and where the row is shown before the scroll to it begins.
enum ReadingJumpApproach: Equatable {
    case fromAbove, fromBelow

    /// How many screens away a row is at least for the jump to begin close to it.
    static let nearestInScreens: CGFloat = 2

    /// The row at the bottom of the screen, or most of a screen above its top: a point of the row meets the same point of
    /// the screen, so one as far above both as this puts the row that far above.
    var anchor: UnitPoint {
        switch self {
        case .fromAbove: .bottom
        case .fromBelow: UnitPoint(x: 0.5, y: -0.9)
        }
    }
}

struct MarkdownPreview: View {
    let source: String
    let path: VaultPath
    let root: URL
    let index: VaultIndex
    let configuration: ReadingConfiguration
    @Binding var headingScrollRequest: HeadingScrollRequest?
    /// The last request shown, kept by the note's session so switching tabs or views
    /// does not jump to it again.
    @Binding var handledScrollToken: UUID?
    let navigate: (String, Bool) -> Void
    /// Opens a PDF in the PDF pane at a zero-based page index.
    let openPDF: (VaultPath, Int) -> Void
    let updateProperties: (([NoteProperty]) -> Void)?
    /// Lets bases in the note run; nil shows their YAML.
    var baseContext: BaseEmbedContext? = nil
    /// Folded headings, shared with the editor; nil where headings do not fold.
    var folding: ReadingFolding? = nil
    /// Keeps the last build of the note across switches between reading and editing, which
    /// discard this view; nil builds the note each time it is shown.
    var blocksCache: ReadingBlocksCache? = nil
    var savedPosition: ReadingPosition? = nil
    /// Where to start, once: the editor's text where the editor showed it when the note switched to reading, or the
    /// line the note was left at, nil keeps the reading view's own saved position.
    var takeStart: (() -> NoteViewStart?)? = nil
    /// Whether the view is hidden until it has placed the text the editor showed (`takeStart`), so that text is not
    /// seen at another place first. Read when the view is made.
    var startsHidden = false
    /// Told once the note's text is on the page at the place it starts at, or that there is none to show.
    var didShowText: (() -> Void)? = nil
    /// Ticks or unticks a task of this note, or of a note it embeds; nil draws checkboxes
    /// as pictures. False when the note no longer has the task at that place.
    var toggleTask: (@MainActor (VaultPath, ReadingTasks.Location) async -> Bool)? = nil
    /// Highlights and formats the text selected in the note; nil where a selection is only copied and shared.
    var selectionEditing: ReadingSelectionEditing? = nil
    /// How long a jump to a heading lets the lazy stack lay out between its scrolls.
    static let headingScrollSettlingDelay = Duration.milliseconds(80)
    /// How long an animated jump to a heading is left to run before the stack's place is checked.
    static let headingScrollAnimationDuration = Duration.milliseconds(450)
    /// How long the stack is left to show the place a jump from far off starts its scroll at: a frame, so that the scroll
    /// follows without a stop.
    static let headingApproachDelay = Duration.milliseconds(17)
    /// The clock a jump to a heading waits on; a test moves it by hand.
    var headingScrollClock: any ApplicationClock = LiveApplicationClock()
    @State private var scrollPosition = ScrollPosition(y: 0)
    @Environment(\.noteTypography) private var typography
    @Environment(\.noteTheme) private var theme
    /// The window's link cards, while Page Preview is on.
    @Environment(\.linkPreviews) private var linkPreviews
    @State private var readingLinkPreviews = ReadingLinkPreviews()
    /// The picture inside the text the pointer rests on, whose buttons show over it.
    @State private var pictureHover = ReadingPictureHover()
    @Environment(\.readingImageActions) private var imageActions
    /// The readable column: Graphite's, or the vault theme's line width at this text size.
    private var readableColumnWidth: CGFloat {
        theme?.readableColumnWidth(forTextSize: configuration.textSize) ?? ReadingConfiguration.readableColumnWidth(forTextSize: configuration.textSize)
    }
    @State private var hasRestoredPosition = false
    /// Counts the layouts of a view that goes back to the place it was left at: each is followed by a step there, in the
    /// same frame (`ReadingReturn`).
    @State private var comebackLayoutCount = 0
    /// Keeps the view at its top while its width changes (`ReadingTopHold`).
    @State private var topHold = ReadingTopHold()
    /// Whether the view is placing the text the editor showed, hidden meanwhile, nil until the view knows, while
    /// `startsHidden` says.
    @State private var isPlacingShownText: Bool?
    /// Room below the note's end, for the editor's text near the end to be shown where the editor showed it: the editor
    /// scrolls past the end of a note (`EditorRoomBelowText`), the reading view only as far as the placing needs.
    @State private var roomBelowShownText: CGFloat = 0
    @State private var pendingRestorationOffset: CGFloat?
    /// Where this view was before it restored the saved position, when nothing was saved:
    /// its first layout settling, or a scroll that came first. Kept apart from the saved
    /// position, so it is never taken for one and restored over a scroll.
    @State private var offsetBeforeRestoring: CGFloat?
    @State private var blocks: [RenderedBlock] = []
    /// Room above and below the note's column; a cover reaches up through it to the view's top.
    static let verticalPaddingPoints: CGFloat = 32
    /// Where the inline title's end is measured, from the content's top.
    private static let titleCoordinateSpace = "readingContent"
    @State private var pageLook = ReadingPageLook()
    @State private var foldKeys = ReadingFoldKeys()
    /// Where the note's own top-level blocks start in its text, by block, for dragging headings (`ReadingSectionDrags`).
    @State private var blockOffsets: [String: Int] = [:]
    /// Where the view is scrolled, and how often by hand; kept out of the view's state, which each would otherwise
    /// update as the note scrolls.
    @State private var scrollState = ReadingScrollState()
    /// Counts the times the view lost every block, each of which may have left it below the text (`ReadingBelowTheText`).
    @State private var belowTextReturnCount = 0
    /// Counts the jumps to the end that stopped before the note's (`ReadingJumpToTheEnd`).
    @State private var shortJumpCount = 0
    /// Which stack of blocks this is: another one is made to find the way back from below the text.
    @State private var blockStackCount = 0
    /// Whether that stack makes the blocks out of sight too (`ReadingBelowTheText.mostBlocksMadeAtOnce`).
    @State private var makesEveryBlock = false
    /// The title's growth is the headings' (`HeadingGrowth`).
    @Environment(\.headingGrowth) private var setHeadingGrowth
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var errorMessage: String?
    /// Whether the last build had embeds it could not find, which may appear once indexed.
    @State private var hasMissingEmbeds = false
    /// What `blocks` were built from.
    @State private var shownBuildKey: ReadingBuildKey?
    /// Counts the builds shown, so the blocks' view tells a new build from the same one.
    @State private var blocksVersion = 0
    /// What the blocks do when tapped, in one object that stays (`ReadingNoteBlocks`).
    @State private var blockActions = ReadingBlockActions()
    /// What the menu of a selection offers (`selectionEditing`), in one object that stays likewise.
    @State private var selectionFormatting = ReadingSelectionFormatting()
    /// The note's players, which Live Preview shares (`MarkdownSession.mediaPlayers`); the view's own where none is given.
    @Environment(\.readingMediaPlayers) private var notePlayers
    @Environment(\.noteTitleInBar) private var titleInBar
    @State private var ownPlayers = ReadingMediaPlayers()
    private var mediaPlayers: ReadingMediaPlayers { notePlayers ?? ownPlayers }
    /// Which of the note's web frames hold their page, the few nearest the screen.
    @State private var webFrameLiveViews = WebFrameLiveViews()
    /// Counts the tasks ticked in embedded notes. Their text is read from their files, so
    /// the note is built again although its own text is the same.
    @State private var embeddedNoteTaskEditCount = 0
    @State private var picturesAhead = ReadingPicturesAhead()
    /// How wide the note's column is, which the pictures inside a line fit from their first layout on.
    @State private var textColumn = TextColumnWidth()
    #if canImport(UIKit)
    /// The pictures of the note's diagrams, painted off the main actor and kept while the view is open.
    @State private var diagramPictures = ReadingDiagramPictures()
    #endif

    /// What builds the note again when it changes: its text, the files its shown build embeds, how it is drawn, and the
    /// index while an embed is missing.
    private var buildRequest: ReadingBuildRequest {
        ReadingBuildRequest(source: ExactText(source), fileVersion: configuration.fileVersion(ofEmbedTargets: shownBuildKey?.embedTargets ?? []),
                            renderingHash: configuration.hashValueForReload,
                            indexVersion: hasMissingEmbeds ? configuration.indexVersion : -1, embeddedNoteTaskEditCount: embeddedNoteTaskEditCount)
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                ReadingBlockStack(makesEveryBlock: makesEveryBlock) {
                    ReadingPageHeader(pageLook: pageLook, notePath: path, textSize: configuration.textSize, topInset: Self.verticalPaddingPoints)
                    if let inlineTitle = configuration.inlineTitle {
                        Text(inlineTitle)
                            .font(InlineTitleStyle.swiftUIFont(textSize: configuration.textSize, typography: typography, theme: theme,
                                                              growth: HeadingGrowth.shown(setFor: setHeadingGrowth, dynamicTypeSize: dynamicTypeSize)))
                            .foregroundStyle(theme?.inlineTitleColor.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(.primary))
                            .accessibilityAddTraits(.isHeader)
                            .padding(.bottom, 6)
                            .startingFromTheSide(ofFirstLetterIn: inlineTitle)
                            .onGeometryChange(for: CGFloat.self) { geometry in
                                geometry.frame(in: .named(Self.titleCoordinateSpace)).maxY
                            } action: { bottom in titleInBar?.recordReadingTitle(bottom: bottom, of: path) }
                    }
                    // The jump holds the note's request alone, not this view (`ReadingBlockActions`). Asked for as the Outline's, it unfolds
                    // the section the heading is in, and a newer jump ends an older one.
                    let _ = blockActions.update(navigate: navigate, scrollToHeading: { [headingScrollRequest = $headingScrollRequest] anchor in
                        headingScrollRequest.wrappedValue = HeadingScrollRequest(anchor: anchor)
                    }, openPDF: openPDF, updateProperties: updateProperties, toggleFold: folding?.toggle)
                    let _ = selectionFormatting.update(editing: selectionEditing, blockOffsets: blockOffsets,
                                                       shownNoteText: shownBuildKey?.source ?? source)
                    ReadingNoteBlocks(blocks: blocks, blocksVersion: blocksVersion, root: root, textSize: configuration.textSize,
                                      foldedKeys: folding?.foldedKeys, declaredPropertyTypes: configuration.declaredPropertyTypes,
                                      canUpdateProperties: updateProperties != nil, blockPositions: savedPosition, actions: blockActions)
                    if let errorMessage { Text(errorMessage).foregroundStyle(.secondary) }
                }
                .id(blockStackCount)
                .modifier(ReadingSelectAll(blocks: blocks, root: root))
                .laidOutFromTheRight(configuration.runsFromRightToLeft)
                // One column for the title, the properties, the text and every block, bases
                // included: the readable column, or the view inside its margins (HUNT-324).
                .frame(maxWidth: configuration.usesReadableLineLength ? readableColumnWidth : .infinity, alignment: .leading)
                .padding(.horizontal, ReadingConfiguration.minimumHorizontalMargin).padding(.vertical, Self.verticalPaddingPoints)
                .padding(.bottom, roomBelowShownText)
                .frame(maxWidth: .infinity)
                .coordinateSpace(.named(Self.titleCoordinateSpace))
                // Where the content's top is, for where the visible part of the view begins (`ReadingPosition.visibleTop`).
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.frame(in: .named(ReadingCoordinateSpace.name)).minY
                } action: { contentTop in
                    savedPosition?.recordContentTop(contentTop)
                }
            }
            .scrollPosition($scrollPosition)
            .opacity(isPlacingShownText ?? startsHidden ? 0 : 1)
            // On the iPhone the text fades out under the bottom bar: the bar's automatic edge effect drew nothing over the
            // reading view, and the words showed through its glass (persona review, 2026-12-04).
            .scrollEdgeEffectStyle(SettingsDevice.current == .phone ? .soft : nil, for: .bottom)
            .textual.linkHoverAction(ReadingPictureHover.linkHoverAction(pictures: imageActions == nil ? nil : pictureHover,
                                                                       previews: linkPreviews.map { model in (readingLinkPreviews, model) }, sourceNote: path))
            .overlay { if let imageActions { ReadingPictureHoverLayer(hover: pictureHover, actions: imageActions) } }
            .coordinateSpace(.named(ReadingCoordinateSpace.name))
            .modifier(ReadingPropertySwipePage())
            .onChange(of: path) { earlierNote, note in titleInBar?.renameReading(from: earlierNote, to: note) }
            .onScrollGeometryChange(for: ReadingViewport.self) { geometry in
                // The container's size leaves out the insets already: counted again, the bars of the iPhone put the end 208
                // points below the last place the view can scroll to.
                ReadingViewport(verticalOffset: max(0, geometry.contentOffset.y + geometry.contentInsets.top),
                                maximumVerticalOffset: max(0, geometry.contentSize.height - geometry.containerSize.height),
                                topInset: geometry.contentInsets.top, height: geometry.containerSize.height, width: geometry.containerSize.width)
            } action: { _, viewport in
                follow(viewport)
                if savedPosition?.comeback != nil { comebackLayoutCount += 1 }
                savedPosition?.visibleHeight = viewport.height - viewport.topInset
                savedPosition?.recordShownVerticalOffset(viewport.verticalOffset, topInset: viewport.topInset)
                titleInBar?.followReading(note: path, visibleTop: viewport.verticalOffset)
                // Until a saved position is restored, the view's first offsets must not
                // replace it. With nothing saved, they are kept aside, and recorded once the
                // view knows it has nothing to restore. An offset recorded straight away, such
                // as one taken while the view settles under the window's bars, was restored
                // as if saved, and pulled back a scroll made meanwhile.
                guard hasRestoredPosition else {
                    if (savedPosition?.verticalOffset ?? 0) == 0 { offsetBeforeRestoring = viewport.verticalOffset }
                    return
                }
                if let pendingRestorationOffset {
                    let reachableOffset = min(pendingRestorationOffset, viewport.maximumVerticalOffset)
                    guard abs(viewport.verticalOffset - reachableOffset) < 1 else { return }
                    self.pendingRestorationOffset = nil
                }
                savedPosition?.verticalOffset = viewport.verticalOffset
            }
            .onScrollPhaseChange { _, phase in
                scrollState.isScrolledByHand = phase == .tracking || phase == .interacting || phase == .decelerating
                // Direct scrolling always takes precedence over an old checkpoint,
                // including when edits have shortened the document since it was read.
                if phase == .interacting {
                    pendingRestorationOffset = nil
                    savedPosition?.endComeback()
                    scrollState.handScrollCount += 1
                    scrollState.jumpToTheEnd.end()
                    linkPreviews?.close()
                    pictureHover.hide()
                }
            }
            .environment(\.baseEmbedContext, baseContext)
            .environment(\.readingFoldKeys, foldKeys)
            .environment(\.readingSelectionFormatting, selectionEditing == nil ? nil : selectionFormatting)
            .environment(\.readingSectionDrags, ReadingSectionDrags(notePath: path, noteText: shownBuildKey?.source ?? source, vaultRoot: root,
                                                                               blockOffsets: blockOffsets))
            .environment(\.readingMediaPlayers, mediaPlayers)
            .environment(\.webFramePresentation, .live)
            .environment(\.webFrameLiveViews, webFrameLiveViews)
            .environment(\.readingCodeCopying, .toPasteboard)
            .environment(\.readingTaskContext, toggleTask.map { toggleTask in
                ReadingTaskContext(note: path) { note, location in await toggle(location, in: note, with: toggleTask) }
            })
            .environment(\.embeddedImageColumnWidth, configuration.usesReadableLineLength ? readableColumnWidth : nil)
            // A diagram's SVG without a title is named after the note.
            .environment(\.readingDiagramNoteName, path.stem)
            .followingEmbeddedFiles(of: configuration)
            .environment(\.readingPicturesAhead, picturesAhead)
            .textual.expectedWidth(of: textColumn)
            #if canImport(UIKit)
            .environment(\.readingDiagramPictures, diagramPictures)
            #endif
            .environment(\.embeddedImageZoomScale, NoteFontSize.zoomScale(forTextSize: configuration.textSize))
            // Runs again once blocks exist: a note opened by a link or a search match is
            // asked to scroll before it has built anything to scroll to.
            .task(id: "\(blocks.count)-\(headingScrollRequest?.token.uuidString ?? "")") {
                guard !blocks.isEmpty else { return }
                topHold.isPaused = true
                defer { topHold.isPaused = false }
                // A jump asked for while the note is already shown scrolls there; one that opens the note starts there.
                let isNoteShownAlready = hasRestoredPosition
                // Switched from writing, or opened where it was left: the line that was at the
                // top. A link or a search match to show wins over it.
                if !hasRestoredPosition, let start = takeStart?() {
                    hasRestoredPosition = true
                    savedPosition?.endComeback()
                    await begin(at: start, scrollProxy: scrollProxy)
                }
                // Shown whatever happened to the placing: cancelled, or nothing to place.
                isPlacingShownText = false
                didShowText?()
                if !hasRestoredPosition, savedPosition?.comeback != nil {
                    // This task can begin before the first layout, whose steps lead back.
                    do { try await headingScrollClock.sleep(for: Self.headingApproachDelay) } catch { return }
                    stepBack(scrollProxy: scrollProxy)
                    hasRestoredPosition = true
                    savedPosition?.verticalOffset = scrollState.viewport.verticalOffset
                }
                if !hasRestoredPosition {
                    hasRestoredPosition = true
                    if headingScrollRequest == nil || headingScrollRequest?.token == handledScrollToken,
                       let verticalOffset = savedPosition?.verticalOffset, verticalOffset > 0 {
                        pendingRestorationOffset = verticalOffset
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        scrollPosition.scrollTo(y: verticalOffset)
                    } else if (savedPosition?.verticalOffset ?? 0) == 0, let offsetBeforeRestoring {
                        // Nothing to restore: where the view already is, as after a first scroll.
                        savedPosition?.verticalOffset = offsetBeforeRestoring
                    }
                }
                // Cancelled by a newer jump: that one's own task makes it, and this one must not mark it as made.
                guard !Task.isCancelled, let request = headingScrollRequest, request.token != handledScrollToken else { return }
                pendingRestorationOffset = nil
                handledScrollToken = request.token
                guard !request.anchor.isEmpty else { return }
                await scroll(toTarget: request.readingScrollTarget(in: blocks), scrollProxy: scrollProxy, isAnimated: isNoteShownAlready)
            }
            .onChange(of: comebackLayoutCount) { stepBack(scrollProxy: scrollProxy) }
            .onChange(of: savedPosition?.blocksLoss.count) { if !scrollState.isReturningFromBelowTheText { belowTextReturnCount += 1 } }
            .task(id: belowTextReturnCount) { await returnFromBelowTheText(scrollProxy: scrollProxy) }
            .task(id: shortJumpCount) { await finishJumpToTheEnd(scrollProxy: scrollProxy) }
        }
        // Before the view is first drawn: the task below runs after it, and the note came back as an empty page first.
        .onAppear {
            savedPosition?.endComeback()
            if blocks.isEmpty, let keptBuild { showAtPlaceLeft(keptBuild) }
        }
        .task(id: buildRequest) {
            if let shownBuildKey, shownBuildKey.describesBuild(of: source, path: path, root: root, configuration: configuration) { return }
            if blocks.isEmpty, let keptBuild {
                showAtPlaceLeft(keptBuild)
                return
            }
            do {
                // Changes around the note that follow each other quickly, as while the vault is indexed, are built once. The
                // note's own text has waited for a pause in typing (`ReadingText`), and a note just shown has nothing to show.
                if !blocks.isEmpty, let shownBuildKey, shownBuildKey.source.isExactly(source) { try await Task.sleep(for: .milliseconds(150)) }
                let build = try await ReadingViewBuilder().build(source: source, note: path, root: root, index: index, configuration: configuration)
                try Task.checkCancellation()
                let hasMissingEmbeds = Self.containsMissingEmbed(build.blocks) || build.hasUnresolvedEmbeds
                let key = ReadingBuildKey(source: source, path: path, root: root, configuration: configuration, dependsOnIndex: hasMissingEmbeds,
                                          embedTargets: build.embedTargets)
                let cachedBuild = ReadingBlocksCache.Build(key: key, blocks: build.blocks, hasMissingEmbeds: hasMissingEmbeds,
                                                          blockLocations: build.blockLocations, foldKeys: build.foldKeys, pageLook: build.pageLook,
                                                          inlineAudioLocations: build.inlineAudioLocations)
                let placeKept = placeKept(in: cachedBuild)
                if blocks.isEmpty { showAtPlaceLeft(cachedBuild) } else { show(cachedBuild) }
                blocksCache?.lastBuild = cachedBuild
                if let placeKept { await stay(at: placeKept) }
            } catch is CancellationError {
            } catch {
                errorMessage.report(error)
                didShowText?()
            }
        }
    }

    /// Brings a heading or footnote to the top. The lazy stack finds only its rows before it
    /// has built them, and a heading below the screen is not built yet, so the row holding
    /// the target is shown first (`bringRowToTop`); then the target inside it.
    private func scroll(toTarget target: String, scrollProxy: ScrollViewProxy, isAnimated: Bool = false) async {
        guard let rowIdentifier = HeadingScrollRequest.readingRowIdentifier(holding: target, in: blocks),
              await bringRowToTop(rowIdentifier, scrollProxy: scrollProxy, isAnimated: isAnimated) else { return }
        scrollProxy.scrollTo(target, anchor: .top)
    }

    /// How many times a row is shown again while the lazy stack settles.
    private static let rowScrollAttemptLimit = 10

    /// The reading follow's viewport, and the top held while the width changes, unless the person scrolled meanwhile or
    /// the view places a saved position or the editor's text.
    private func follow(_ viewport: ReadingViewport) {
        let formerViewport = scrollState.viewport
        scrollState.viewport = viewport
        textColumn.width = min(viewport.width - 2 * ReadingConfiguration.minimumHorizontalMargin,
                               configuration.usesReadableLineLength ? readableColumnWidth : .infinity)
        picturesAhead.columnWidth = textColumn.width
        let isHoldingTop = hasRestoredPosition && pendingRestorationOffset == nil && isPlacingShownText != true && savedPosition?.comeback == nil
        if !isHoldingTop || topHold.isPaused {
            scrollState.jumpToTheEnd.end()
        } else if scrollState.jumpToTheEnd.isShort(from: formerViewport.verticalOffset, end: formerViewport.maximumVerticalOffset,
                                                   to: viewport.verticalOffset, end: viewport.maximumVerticalOffset, height: viewport.height) {
            shortJumpCount += 1
        }
        let widthAndOffset = ReadingWidthAndOffset(width: viewport.width, verticalOffset: viewport.verticalOffset)
        if topHold.follow(widthAndOffset, isEnabled: isHoldingTop, handScrollCount: scrollState.handScrollCount) { scrollPosition.scrollTo(y: 0) }
    }

    /// Shows a row at the top and keeps it there. The stack places a row it has not built by
    /// its estimate of the rows before it, and revises the estimate as distant rows appear,
    /// which moves the row after each scroll, so the row is shown again until it is built and
    /// stays put, a bounded number of times. False when the view went away or the person
    /// scrolled by hand meanwhile, which wins.
    private func bringRowToTop(_ rowIdentifier: String, scrollProxy: ScrollViewProxy, isAnimated: Bool = false) async -> Bool {
        let handScrollCount = scrollState.handScrollCount
        // A jump within the note scrolls there on the surface spring instead of cutting; the stack's corrections after it
        // do not animate. Reduce Motion gives no animation, and so no wait.
        let animation = isAnimated ? GraphiteMotion.animation(for: .surface) : nil
        // From far off, the scroll starts a screen before the row: over the whole way it would build every row it passes.
        if animation != nil, let approach = savedPosition?.approach(toBlock: rowIdentifier) {
            scrollProxy.scrollTo(rowIdentifier, anchor: approach.anchor)
            do { try await headingScrollClock.sleep(for: Self.headingApproachDelay) } catch { return false }
            guard scrollState.handScrollCount == handScrollCount else { return false }
        }
        withAnimation(animation) { scrollProxy.scrollTo(rowIdentifier, anchor: .top) }
        if animation != nil {
            do { try await headingScrollClock.sleep(for: Self.headingScrollAnimationDuration) } catch { return false }
        }
        var previousFrame: CGRect?
        for _ in 0..<Self.rowScrollAttemptLimit {
            do { try await headingScrollClock.sleep(for: Self.headingScrollSettlingDelay) } catch { return false }
            guard scrollState.handScrollCount == handScrollCount else { return false }
            let frame = savedPosition?.frame(ofBlock: rowIdentifier)
            // Built, at the top, and where it was a moment ago.
            if let frame, frame == previousFrame, abs(frame.minY - (savedPosition?.visibleTop ?? 0)) < 1 { break }
            previousFrame = frame
            scrollProxy.scrollTo(rowIdentifier, anchor: .top)
        }
        return true
    }

    /// The view after the stack had time to lay out; nil once a jump to a heading or the place the note was left at shows
    /// its own block, or a scroll by hand since `handScrollCount` wins.
    private func settledPosition(sinceHandScroll handScrollCount: Int) async -> ReadingPosition? {
        do { try await headingScrollClock.sleep(for: Self.headingScrollSettlingDelay) } catch { return nil }
        guard hasRestoredPosition, !topHold.isPaused, scrollState.handScrollCount == handScrollCount else { return nil }
        return savedPosition
    }

    /// Waits until no finger moves the view any more, false when a newer request takes over. A finger still on the scroll
    /// bar set the view back to where the finger was, over every scroll made here: the note went to and fro between its
    /// end and its top, and stayed at the top (HUNT-2132).
    private func scrollByHandEnds() async -> Bool {
        while scrollState.isScrolledByHand {
            do { try await headingScrollClock.sleep(for: Self.headingScrollSettlingDelay) } catch { return false }
        }
        return true
    }

    /// The last of the note's blocks that no fold hides.
    private var lastShownBlock: String? { ReadingBlocksView.visible(blocks, folding: folding, foldKeys: foldKeys).last?.block.id }

    /// Shows the note's end when the view stays on the empty page below it (`ReadingBelowTheText`). Nothing when a block came
    /// meanwhile, as in any other scroll.
    private func returnFromBelowTheText(scrollProxy: ScrollViewProxy) async {
        guard belowTextReturnCount > 0, await scrollByHandEnds() else { return }
        let handScrollCount = scrollState.handScrollCount
        guard isPlacingShownText != true, let position = await settledPosition(sinceHandScroll: handScrollCount), !position.hasLaidOutBlocks,
              ReadingBelowTheText.isPast(verticalOffset: scrollState.viewport.verticalOffset, maximumVerticalOffset: scrollState.viewport.maximumVerticalOffset,
                                         height: scrollState.viewport.height),
              let lastBlock = lastShownBlock else { return }
        // Unseen meanwhile, as the way goes over the note's top. The stack finds no block from where it lost them all, and asked
        // for one it went to and fro without end. A stack made anew at the top finds the last block, as when a note opens, and
        // one that makes every block knows how high they are from then on.
        scrollState.isReturningFromBelowTheText = true
        isPlacingShownText = true
        defer { scrollState.isReturningFromBelowTheText = false; isPlacingShownText = false }
        scrollPosition.scrollTo(y: 0)
        guard await settledPosition(sinceHandScroll: handScrollCount) != nil else { return }
        makesEveryBlock = blocks.count <= ReadingBelowTheText.mostBlocksMadeAtOnce
        blockStackCount += 1
        guard await settledPosition(sinceHandScroll: handScrollCount) != nil else { return }
        await show(lastBlock: lastBlock, sinceHandScroll: handScrollCount, scrollProxy: scrollProxy)
    }

    /// Goes on to the note's end after a jump that stopped where the stack took the end to be (`ReadingJumpToTheEnd`).
    /// Without any block on screen the view is below the text, which `returnFromBelowTheText` looks into.
    private func finishJumpToTheEnd(scrollProxy: ScrollViewProxy) async {
        guard shortJumpCount > 0, await scrollByHandEnds() else { return }
        let handScrollCount = scrollState.handScrollCount
        guard let position = await settledPosition(sinceHandScroll: handScrollCount), position.hasLaidOutBlocks,
              !scrollState.isReturningFromBelowTheText, let lastBlock = lastShownBlock else { return }
        await show(lastBlock: lastBlock, sinceHandScroll: handScrollCount, scrollProxy: scrollProxy)
    }

    /// Scrolls to the note's last block until it is made, in sight, and where it was a moment ago: the stack corrects its
    /// count of the heights above it as it makes them.
    private func show(lastBlock: String, sinceHandScroll handScrollCount: Int, scrollProxy: ScrollViewProxy) async {
        var frame = savedPosition?.frame(ofBlock: lastBlock)
        for _ in 0..<Self.rowScrollAttemptLimit {
            scrollProxy.scrollTo(lastBlock, anchor: (frame?.height ?? 0) > scrollState.viewport.height ? .bottom : .top)
            guard let position = await settledPosition(sinceHandScroll: handScrollCount) else { return }
            let settledFrame = position.frame(ofBlock: lastBlock)
            if let settledFrame, settledFrame == frame, settledFrame.minY < scrollState.viewport.height { return }
            frame = settledFrame
        }
    }

    /// Brings the note's character to the top: its block first, then as far down the block
    /// as the character is, once the block's height is known.
    private func scrollToTop(of noteLocation: Int, scrollProxy: ScrollViewProxy) async {
        pendingRestorationOffset = nil
        // A reading view is made anew for each switch and starts at the top. Asking for the
        // top edge would hold the view there, and SwiftUI applied it again over later scrolls.
        guard noteLocation > 0, let (identifier, fractionDown) = savedPosition?.block(containing: noteLocation) else { return }
        // One scroll to a row far down a long note ended somewhere else: the note was at another
        // place after every switch from writing.
        guard await bringRowToTop(identifier, scrollProxy: scrollProxy), fractionDown > 0 else { return }
        let viewHeight = scrollState.viewport.height
        guard let frame = savedPosition?.frame(ofBlock: identifier),
              let anchor = Self.anchor(showingAtTop: fractionDown, ofRowWithHeight: frame.height, inViewWithHeight: viewHeight) else { return }
        // Asked of the row itself, not as an offset: the offset the view last reported can be
        // one from before the scroll to the row, and sent the view to another part of the note.
        scrollProxy.scrollTo(identifier, anchor: anchor)
    }

    /// Starts where the note switched from writing, unless a link or a search match asks for another place: the line at
    /// `start`'s character at the top, or the editor's text where the editor showed it.
    private func begin(at start: NoteViewStart, scrollProxy: ScrollViewProxy) async {
        guard headingScrollRequest.map({ request in request.token == handledScrollToken }) ?? true else { return }
        switch start {
        case .location(let location): await scrollToTop(of: location, scrollProxy: scrollProxy)
        case .shownText(let snapshot):
            guard let savedPosition else { return }
            isPlacingShownText = true
            pendingRestorationOffset = nil
            let handScrollCount = scrollState.handScrollCount
            await ReadingShownTextPlacement(position: savedPosition, clock: headingScrollClock).show(snapshot,
                isScrolledByHand: { scrollState.handScrollCount != handScrollCount },
                bringIntoStack: { identifier in scrollProxy.scrollTo(identifier, anchor: .top) },
                scrollTo: { offset in scrollPosition.scrollTo(y: offset) },
                didPlace: { isPlacingShownText = false; didShowText?() }, addRoomBelow: { room in roomBelowShownText += room })
        }
    }

    /// The note's last build, while it still says how the note is drawn now.
    private var keptBuild: ReadingBlocksCache.Build? {
        guard let lastBuild = blocksCache?.lastBuild,
              lastBuild.key.describesBuild(of: source, path: path, root: root, configuration: configuration) else { return nil }
        return lastBuild
    }

    /// Shows a note that comes back with its tab in the view's first frame, at the text it was left at. Shown by the view's
    /// tasks, it was an empty page, then the note's top, and only then near its place. A link, a search match, or the text
    /// the editor showed (`startsHidden`) has a place of its own, which the view's task goes to.
    private func showAtPlaceLeft(_ build: ReadingBlocksCache.Build) {
        show(build)
        guard !hasRestoredPosition, !startsHidden, headingScrollRequest == nil || headingScrollRequest?.token == handledScrollToken,
              let savedPosition, savedPosition.verticalOffset > 0 else { return }
        let shownBlocks = ReadingBlocksView.visible(build.blocks, folding: folding, foldKeys: build.foldKeys)
        guard savedPosition.beginComeback(showing: shownBlocks.lazy.map(\.block.id)) else { return }
        // About there, for the first layout; the steps after it go to the text itself.
        scrollPosition.scrollTo(y: savedPosition.verticalOffset)
    }

    /// Makes the next step back to the place the view was left at.
    private func stepBack(scrollProxy: ScrollViewProxy) {
        let viewport = scrollState.viewport
        guard let (block, step) = savedPosition?.nextStepBack(verticalOffset: viewport.verticalOffset, maximumVerticalOffset: viewport.maximumVerticalOffset,
                                                              viewHeight: viewport.height) else { return }
        switch step {
        case .showBlock(let anchor): scrollProxy.scrollTo(block, anchor: anchor)
        case .scroll(let verticalOffset): scrollPosition.scrollTo(y: verticalOffset)
        case .arrived: break
        }
    }

    /// Where the text being read is in a build of the note changed above it; nil while the view is on its way elsewhere.
    private func placeKept(in build: ReadingBlocksCache.Build) -> ReadingPlaceLeft? {
        guard !blocks.isEmpty, hasRestoredPosition, pendingRestorationOffset == nil, isPlacingShownText != true, !topHold.isPaused,
              !scrollState.isScrolledByHand, !scrollState.isReturningFromBelowTheText, let shownBuildKey else { return nil }
        return savedPosition?.placeKept(from: shownBuildKey.source, in: build)
    }

    /// Goes back to the text that was at the top, which the blocks above it moved as they changed.
    private func stay(at place: ReadingPlaceLeft) async {
        savedPosition?.beginComeback(to: place)
        defer { savedPosition?.finishComeback() }
        for _ in 0..<ReadingReturn.mostSteps {
            do { try await headingScrollClock.sleep(for: Self.headingApproachDelay) } catch { return }
            guard savedPosition?.comeback != nil else { return }
            comebackLayoutCount += 1
        }
    }

    private func show(_ build: ReadingBlocksCache.Build) {
        savedPosition?.blockLocations = build.blockLocations
        foldKeys = build.foldKeys
        blockOffsets = Dictionary(build.blockLocations.map { location in (location.blockIdentifier, location.noteOffset) }) { first, _ in first }
        blocks = build.blocks; errorMessage = nil
        if pageLook != build.pageLook { pageLook = build.pageLook }
        blocksVersion += 1
        hasMissingEmbeds = build.hasMissingEmbeds
        shownBuildKey = build.key
        if build.blocks.isEmpty { didShowText?() }
        mediaPlayers.keepPlaybacks(for: Self.mediaLocations(in: build.blocks).union(build.inlineAudioLocations))
        picturesAhead.showNote(build.blocks)
        #if canImport(UIKit)
        diagramPictures.showNote(build.blocks)
        #endif
    }

    /// Ticks a task and has the note drawn again.
    private func toggle(_ location: ReadingTasks.Location, in note: VaultPath,
                        with toggleTask: @MainActor (VaultPath, ReadingTasks.Location) async -> Bool) async -> Bool {
        let didToggle = await toggleTask(note, location)
        if note != path {
            // Also after a tap that changed nothing: the embedded note has changed since
            // it was read, and its tasks are found again.
            shownBuildKey = nil
            embeddedNoteTaskEditCount += 1
        }
        return didToggle
    }
}

/// Where the reading view is scrolled, kept out of the view's state.
@MainActor
fileprivate final class ReadingScrollState {
    var viewport = ReadingViewport(verticalOffset: 0, maximumVerticalOffset: 0, topInset: 0)
    /// How many times the person began scrolling by hand, so a scroll still settling gives way.
    var handScrollCount = 0
    /// While fingers are on the page or its scroll bar, or the scroll they began runs out.
    var isScrolledByHand = false
    var jumpToTheEnd = ReadingJumpToTheEnd()
    /// While the view goes from the empty page below the text to the note's end (`ReadingBelowTheText`).
    var isReturningFromBelowTheText = false
}

/// What the note's blocks do when tapped: follow a link, scroll to a heading, open a PDF,
/// change the properties, fold a heading. The reading view makes new closures for these at
/// every update; kept in one object whose identity stays, they
/// do not make the blocks' view go over every block of the note again.
///
/// The view keeps this object in its state, so nothing here may hold the view: a closure of the view does, with all its state,
/// this object included, and the note with its built text then stayed in memory after its tab was closed. A jump to a heading,
/// which only the view can make, is therefore asked for as the Outline asks for one (`headingScrollRequest`).
@MainActor
final class ReadingBlockActions {
    private(set) var navigate: (String, Bool) -> Void = { _, _ in }
    private(set) var scrollToHeading: (String) -> Void = { _ in }
    private(set) var openPDF: (VaultPath, Int) -> Void = { _, _ in }
    private(set) var updateProperties: (([NoteProperty]) -> Void)?
    private(set) var toggleFold: ((String) -> Void)?

    func update(navigate: @escaping (String, Bool) -> Void, scrollToHeading: @escaping (String) -> Void,
                openPDF: @escaping (VaultPath, Int) -> Void, updateProperties: (([NoteProperty]) -> Void)?, toggleFold: ((String) -> Void)?) {
        self.navigate = navigate; self.scrollToHeading = scrollToHeading; self.openPDF = openPDF
        self.updateProperties = updateProperties; self.toggleFold = toggleFold
    }
}

/// The note's own blocks in the reading view. It holds only values and the actions' object,
/// and SwiftUI compares it with `==`, so an update of the note's view does not
/// go over every block of a long note again (2,600 blocks for a 0.8 MB note). It is not
/// wrapped in `.equatable()`: that makes it one view to the lazy stack around it, which then
/// makes every block of the note at once (900 ms of the main thread at each update, seen while
/// this was written).
private struct ReadingNoteBlocks: View, Equatable {
    let blocks: [RenderedBlock]
    /// Which build of the note `blocks` are.
    let blocksVersion: Int
    let root: URL
    let textSize: Double
    let foldedKeys: Set<String>?
    let declaredPropertyTypes: [String: PropertyType]
    let canUpdateProperties: Bool
    let blockPositions: ReadingPosition?
    let actions: ReadingBlockActions

    nonisolated static func == (leftBlocks: ReadingNoteBlocks, rightBlocks: ReadingNoteBlocks) -> Bool {
        MainActor.assumeIsolated {
            leftBlocks.blocksVersion == rightBlocks.blocksVersion && leftBlocks.root == rightBlocks.root
                && leftBlocks.textSize == rightBlocks.textSize && leftBlocks.foldedKeys == rightBlocks.foldedKeys
                && leftBlocks.declaredPropertyTypes == rightBlocks.declaredPropertyTypes
                && leftBlocks.canUpdateProperties == rightBlocks.canUpdateProperties
                && leftBlocks.blockPositions === rightBlocks.blockPositions && leftBlocks.actions === rightBlocks.actions
        }
    }

    var body: some View {
        // Each closure asks the actions' object at the time it runs, for the latest one.
        ReadingBlocksView(blocks: blocks, root: root, textSize: textSize,
                          navigate: { [actions] target, isWiki in actions.navigate(target, isWiki) },
                          scrollToHeading: { [actions] anchor in actions.scrollToHeading(anchor) },
                          openPDF: { [actions] path, pageIndex in actions.openPDF(path, pageIndex) },
                          updateProperties: canUpdateProperties ? { [actions] properties in actions.updateProperties?(properties) } : nil,
                          folding: foldedKeys.map { keys in ReadingFolding(foldedKeys: keys) { [actions] key in actions.toggleFold?(key) } },
                          headingSpacing: ReadingHeadingSpacing(blockSpacing: ReadingBlocksView.blockSpacingPoints),
                          declaredPropertyTypes: declaredPropertyTypes, blockPositions: blockPositions)
    }
}

/// What starts a new build of the reading view: SwiftUI compares it at every update of the
/// view. The note's text is compared, not hashed: comparing a text with itself, the same storage, takes no time,
/// where hashing read the whole note at every update, long enough to hold the main thread in a long note
/// (`Character.hashValue` under `MarkdownPreview.body`, the physical iPad, 2026-10-12).
private struct ReadingBuildRequest: Equatable {
    let source: ExactText
    /// `ReadingConfiguration.fileVersion(ofEmbedTargets:)` of the files the shown build embeds.
    let fileVersion: Int
    let renderingHash: Int
    let indexVersion: Int
    let embeddedNoteTaskEditCount: Int
}

/// What a reading-view build depends on.
struct ReadingBuildKey: Equatable {
    let source: String
    let path: VaultPath
    let root: URL
    /// What the note's embeds name, whose files' changes build it again; empty where they are not counted.
    let embedTargets: [String]
    /// `ReadingConfiguration.fileVersion(ofEmbedTargets:)` of those embeds when it was built.
    let fileVersion: Int
    let renderingHash: Int
    /// The index version of a build that had embeds it could not find; nil when later
    /// indexing cannot change the build.
    let indexVersion: Int?

    init(source: String, path: VaultPath, root: URL, configuration: ReadingConfiguration, dependsOnIndex: Bool, embedTargets: [String] = []) {
        self.source = source; self.path = path; self.root = root
        self.embedTargets = embedTargets
        fileVersion = configuration.fileVersion(ofEmbedTargets: embedTargets)
        renderingHash = configuration.hashValueForReload
        indexVersion = dependsOnIndex ? configuration.indexVersion : nil
    }

    /// Whether building `source` with `configuration` now would give the blocks built for this key.
    func describesBuild(of source: String, path: VaultPath, root: URL, configuration: ReadingConfiguration) -> Bool {
        self.path == path && self.root == root && fileVersion == configuration.fileVersion(ofEmbedTargets: embedTargets)
            && renderingHash == configuration.hashValueForReload && (indexVersion == nil || indexVersion == configuration.indexVersion)
            && self.source.isExactly(source)
    }
}

/// The last reading-view build of one note, kept by the note's session so that switching
/// from editing back to reading shows the note at once instead of building it again.
@MainActor
final class ReadingBlocksCache {
    struct Build {
        let key: ReadingBuildKey
        let blocks: [RenderedBlock]
        let hasMissingEmbeds: Bool
        var blockLocations: [ReadingBlockLocation] = []
        var foldKeys = ReadingFoldKeys()
        var pageLook = ReadingPageLook()
        var inlineAudioLocations: Set<URL> = []
    }

    var lastBuild: Build?

    init() {}
}

extension ReadingConfiguration {
    /// Everything except the drawing version (tracked separately) that changes rendering.
    var hashValueForReload: Int {
        var hasher = Hasher()
        hasher.combine(usesStrictLineBreaks); hasher.combine(colorsEnabled); hasher.combine(showsProperties)
        hasher.combine(paletteHexByName.sorted { firstEntry, secondEntry in firstEntry.key < secondEntry.key }.map { entry in entry.key + entry.value })
        hasher.combine(declaredPropertyTypes.sorted { firstEntry, secondEntry in firstEntry.key < secondEntry.key }.map { entry in entry.key + "=" + entry.value.rawValue })
        hasher.combine(pluginCodeBlockLanguages.sorted())
        hasher.combine(marksUnresolvedLinks)
        hasher.combine(runsPluginPostProcessors)
        hasher.combine(dividesMarkdownIntoSections)
        hasher.combine(usesPhoneEmbeds)
        hasher.combine(diagramFontPostScriptName)
        hasher.combine(drawsCover); hasher.combine(drawsPageLook); hasher.combine(noteIconLinkPrefixes.version)
        return hasher.finalize()
    }
}

/// Renders a list of blocks; used for the note itself, callout bodies, and transclusions.
/// Folded headings in reading view: the same keys as the editor's (`NoteFolding`), so a
/// heading folded while editing is folded when reading, and the other way round.
struct ReadingFolding {
    let foldedKeys: Set<String>
    let toggle: (String) -> Void
}

struct ReadingBlocksView: View {
    /// The space between blocks, as the note's own column lays them out.
    static let blockSpacingPoints: CGFloat = 14
    let blocks: [RenderedBlock]
    let root: URL
    let textSize: Double
    let navigate: (String, Bool) -> Void
    let scrollToHeading: (String) -> Void
    let openPDF: (VaultPath, Int) -> Void
    let updateProperties: (([NoteProperty]) -> Void)?
    /// Only the note's own top-level blocks fold; callouts and embeds do not.
    var folding: ReadingFolding? = nil
    /// Obsidian's space around headings, for the note's own column; nil in callouts, embeds, slides and previews.
    var headingSpacing: ReadingHeadingSpacing? = nil
    /// The types the properties block was parsed with, which also decide how it shows them.
    var declaredPropertyTypes: [String: PropertyType] = [:]
    @Environment(\.propertySuggestionLookup) private var propertySuggestions
    /// Follows where the note's own blocks are as the view scrolls; nil for embedded notes.
    var blockPositions: ReadingPosition? = nil
    @Environment(\.readingFoldKeys) private var foldKeys
    @Environment(\.readingSectionDrags) private var sectionDrags
    /// Draws plugins' code blocks; nil where plugins do not draw, which shows them as code.
    @Environment(\.communityPluginCodeBlocks) private var pluginCodeBlocks
    @Environment(\.drawsCalloutLayouts) private var drawsCalloutLayouts

    /// Each block with its heading's fold key, and whether a folded heading above hides it.
    static func visible(_ blocks: [RenderedBlock], folding: ReadingFolding?,
                        foldKeys: ReadingFoldKeys) -> [(block: RenderedBlock, foldKey: String?, hasBody: Bool)] {
        guard let folding else { return blocks.map { block in (block, nil, false) } }
        var result: [(block: RenderedBlock, foldKey: String?, hasBody: Bool)] = []
        var hidingLevel: Int?
        for (blockIndex, block) in blocks.enumerated() {
            var foldKey: String?
            var level: Int?
            if case .heading(_, let headingLevel, _, _) = block {
                level = headingLevel
                // The editor's key, taken from the note as written (`ReadingFoldKeys`).
                foldKey = foldKeys.headingKeysByBlock[block.id]
            }
            if let hidden = hidingLevel {
                if let level, level <= hidden { hidingLevel = nil } else { continue }
            }
            // Something under the heading, before the next heading of its level or higher.
            let hasBody: Bool = {
                guard let level, blockIndex + 1 < blocks.count else { return false }
                if case .heading(_, let nextLevel, _, _) = blocks[blockIndex + 1], nextLevel <= level { return false }
                return true
            }()
            result.append((block, foldKey, hasBody))
            if let level, let foldKey, hasBody, folding.foldedKeys.contains(foldKey) { hidingLevel = level }
        }
        return result
    }

    var body: some View {
        let shownBlocks = Self.visible(blocks, folding: folding, foldKeys: foldKeys)
        let spacing = headingSpacing.map { spacing in spacing.extraPadding(around: shownBlocks.map(\.block), textSize: CGFloat(textSize)) } ?? [:]
        ForEach(shownBlocks, id: \.block.id) { entry in
            blockView(for: entry)
                .modifier(LaidOutFromItsSide(side: entry.block.side))
                .padding(.top, spacing[entry.block.id]?.top ?? 0)
                .padding(.bottom, spacing[entry.block.id]?.bottom ?? 0)
                .modifier(ReadingBlockPositionReporter(blockIdentifier: entry.block.id, positions: blockPositions,
                                                       roomAbove: spacing[entry.block.id]?.top ?? 0))
                // The note's own block, which the blocks inside a callout of it keep.
                .transformEnvironment(\.readingNoteBlockIdentifier) { identifier in if blockPositions != nil { identifier = entry.block.id } }
        }
    }

    /// Opens a file a block shows, whatever its name holds.
    private func openFile(_ path: VaultPath) { navigate(WikiLinkResolver.markdownTarget(for: path), false) }

    @ViewBuilder private func blockView(for entry: (block: RenderedBlock, foldKey: String?, hasBody: Bool)) -> some View {
            let block = entry.block
            switch block {
            case .properties(let properties, let hiddenKeys):
                PropertiesPanel(properties: properties, update: updateProperties, follow: navigate, declaredTypes: declaredPropertyTypes,
                                suggestions: propertySuggestions, hiddenKeys: hiddenKeys)
            case .markdown(_, let text):
                ObsidianMarkdownText(markdown: text, root: root, textSize: textSize, navigate: navigate, scrollToHeading: scrollToHeading)
                    // Where its paragraphs are, for a switch to the editor to keep the one read still.
                    .textual.blockFrameReceiver(blockPositions?.partFrameReceiver(forBlock: block.id, text: text))
                    .coordinateSpace(.named(ReadingPosition.partCoordinateSpaceName))
                    .modifier(ReadingPicturesAheadOfText(blockIdentifier: block.id, text: text))
            case .pluginSection(_, let text, let request):
                if let codeBlocks = pluginCodeBlocks {
                    CommunityPluginSectionView(host: codeBlocks, request: request, textSize: textSize) {
                        ObsidianMarkdownText(markdown: text, root: root, textSize: textSize, navigate: navigate, scrollToHeading: scrollToHeading)
                    }
                } else {
                    ObsidianMarkdownText(markdown: text, root: root, textSize: textSize, navigate: navigate, scrollToHeading: scrollToHeading)
                }
            case .displayMath(_, let text):
                // Centered, as Obsidian shows display math.
                ObsidianMarkdownText(markdown: text, root: root, textSize: textSize, navigate: navigate, scrollToHeading: scrollToHeading)
                    .frame(maxWidth: .infinity)
            case .heading(_, let level, let text, let anchor):
                // On the Mac an open section's chevron shows while the pointer is over its heading, as in Obsidian.
                let heading = PointerRevealing(leadingReach: ReadingHeadingFoldButton.leadingReach) { showsControls in
                    ObsidianMarkdownText(markdown: String(repeating: "#", count: level) + " " + text, root: root, textSize: textSize, navigate: navigate,
                                         scrollToHeading: scrollToHeading)
                        .overlay(alignment: .leading) {
                            if let folding, let foldKey = entry.foldKey, entry.hasBody {
                                ReadingHeadingFoldButton(folding: folding, foldKey: foldKey, headingText: text)
                                    .opacity(showsControls || folding.foldedKeys.contains(foldKey) ? 1 : 0)
                            }
                        }
                }
                .startingFromTheSide(ofFirstLetterIn: text)
                let draggableHeading = heading.sectionDrag(ofBlock: block.id, from: sectionDrags)
                if let anchor { draggableHeading.id(anchor) } else { draggableHeading }
            case .callout(_, let type, let title, let folding, let body):
                switch drawsCalloutLayouts ? CalloutLayout(type: type) : .box {
                case .box:
                    CalloutView(type: type, title: title, folding: folding, root: root, textSize: textSize, navigate: navigate,
                                scrollToHeading: scrollToHeading, foldKeyTitle: foldKeys.calloutTitlesByBlock[block.id],
                                foldOccurrence: foldKeys.calloutOccurrencesByBlock[block.id] ?? 0) {
                        ReadingBlocksView(blocks: body, root: root, textSize: textSize, navigate: navigate, scrollToHeading: scrollToHeading,
                                          openPDF: openPDF, updateProperties: nil)
                    }
                case .columns:
                    CalloutColumnsLayout(weights: foldKeys.columnWeightsByBlock[block.id] ?? []) {
                        ForEach(body) { column in
                            // One subview per column: a blank callout's blocks would each be a column of their own.
                            VStack(alignment: .leading, spacing: Self.blockSpacingPoints) {
                                ReadingBlocksView(blocks: [column], root: root, textSize: textSize, navigate: navigate, scrollToHeading: scrollToHeading,
                                                  openPDF: openPDF, updateProperties: nil)
                            }
                        }
                    }
                case .contentOnly:
                    VStack(alignment: .leading, spacing: Self.blockSpacingPoints) {
                        ReadingBlocksView(blocks: body, root: root, textSize: textSize, navigate: navigate, scrollToHeading: scrollToHeading,
                                          openPDF: openPDF, updateProperties: nil)
                    }
                }
            case .video(_, let location):
                ScreenOrPaperEmbed(block: block) { EmbeddedMediaPlayer(location: location) }
            case .webVideo(_, let video, let writtenTitle):
                ScreenOrPaperEmbed(block: block) { WebVideoCard(video: video, writtenTitle: writtenTitle) }
            case .audio(_, let location, let name):
                ScreenOrPaperEmbed(block: block) { EmbeddedAudioPlayer(location: location, name: name) }
            case .pdf(_, let path, let location, let options):
                ScreenOrPaperEmbed(block: block) {
                    PDFEmbed(path: path, location: location, options: options, fileVersion: 0, openInPane: { pageIndex in openPDF(path, pageIndex) },
                             follow: { target in navigate(target, false) })
                }
            case .transclusion(_, let path, let heading, let body):
                ReadingTransclusionBlock(path: path, heading: heading, blocks: body, root: root, textSize: textSize, navigate: navigate,
                                         scrollToHeading: scrollToHeading, openPDF: openPDF)
            case .base(_, let yaml):
                BaseCodeBlockView(yaml: yaml).textual.excludedFromSelectAll()
            case .baseFile(_, let path, let viewName):
                BaseFileEmbedView(path: path, viewName: viewName, openWithoutContext: openFile).textual.excludedFromSelectAll()
            case .image(_, let path, let location, let displaySize, let version):
                ScreenOrPaperEmbed(block: block) {
                    ReadingImageBlock(blockIdentifier: block.id, path: path, location: location, displaySize: displaySize, version: version)
                }
            case .pictureRow, .documentCard: PhoneEmbedBlock(block: block, navigate: navigate)
            case .footnotes(_, let notes):
                VStack(alignment: .leading, spacing: 8) {
                    Divider().padding(.bottom, 4)
                    ForEach(notes, id: \.number) { footnote in
                        ReadingFootnoteRow(footnote: footnote, textSize: textSize) {
                            ObsidianMarkdownText(markdown: footnote.text, root: root, textSize: textSize * 0.9, navigate: navigate, scrollToHeading: scrollToHeading)
                        }
                        .id(RenderedFootnote.anchor(for: footnote.linkNumber))
                    }
                }
                .padding(.top, 12)
            case .missingEmbed(_, let target):
                MissingEmbedLabel(target: target)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: GraphiteChrome.blockCornerRadius))
            case .pluginCodeBlock(_, let language, let source, let note, let firstLine, let lineCount):
                if let codeBlocks = pluginCodeBlocks {
                    CommunityPluginCodeBlockView(host: codeBlocks, request: CommunityPluginReadingBlockRequest(kind: .codeBlock(language: language), source: source, note: note,
                                                                                                             firstLine: firstLine, lineCount: lineCount),
                                                 textSize: textSize)
                        .textual.excludedFromSelectAll()
                } else {
                    ObsidianMarkdownText(markdown: "```" + language + "\n" + source + "\n```", root: root, textSize: textSize, navigate: navigate, scrollToHeading: scrollToHeading)
                }
            case .diagram(_, let diagram):
                ReadingDiagramView(diagram: diagram, textSize: textSize, root: root, navigate: navigate, scrollToHeading: scrollToHeading)
            case .webFrame(_, let frame):
                // The reading view sets list items in by about their marker's width; Live Preview's lists are not set in.
                WebFrameBlock(frame: frame, textSize: CGFloat(textSize), listItemIndentation: CGFloat(textSize) * 0.9, listMarkerStyle: .primary,
                              offersCommandsBeside: true)
            case .missingSection(_, let path, let subpath):
                Button { openFile(path) } label: {
                    Label(NoteBlocks.missingSectionMessage(subpath: subpath, noteName: path.stem), systemImage: "questionmark.square.dashed")
                        .font(.callout).foregroundStyle(.secondary)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: GraphiteChrome.blockCornerRadius))
                }
                .buttonStyle(.pressedFeedback)
            }
    }
}

/// A callout in the reading view, which opens while the word being read is inside it.
/// The chevron before a heading of the reading view that folds its section. The section opens and closes on the
/// control spring, its chevron turning, as a callout's does.
private struct ReadingHeadingFoldButton: View {
    let folding: ReadingFolding
    let foldKey: String
    let headingText: String
    /// How far before the heading the chevron sits.
    static let leadingReach: CGFloat = 29

    var body: some View {
        let isFolded = folding.foldedKeys.contains(foldKey)
        Button { withAnimation(GraphiteMotion.animation(for: .control)) { folding.toggle(foldKey) } } label: {
            // Drawn in 28 points, centered where the 22-point chevron was, and taking a finger in 44 on a phone, its
            // minimum (the iPhone review of 2026-12-01).
            FoldChevron(isOpen: !isFolded)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle().inset(by: PencilToolbarStyle.isPhone ? -8 : 0))
        }
        .buttonStyle(.borderless)
        // Full strength, open or folded (its turn tells which): at 45 % an open section's chevron was 1.6:1 on white,
        // under the 3:1 a control's symbol needs (measured 2026-12-04).
        .tint(.secondary)
        .offset(x: -Self.leadingReach)
        .accessibilityLabel(isFolded ? "Unfold \(headingText)" : "Fold \(headingText)")
    }
}

/// Reports a block's frame in the reading view as it scrolls, where the note's place is
/// followed (`ReadingPosition`); does nothing for embedded notes.
private struct ReadingBlockPositionReporter: ViewModifier {
    let blockIdentifier: String
    let positions: ReadingPosition?
    /// The empty room the block's frame begins with (`ReadingHeadingSpacing`).
    let roomAbove: CGFloat

    func body(content: Content) -> some View {
        if let positions {
            content.onGeometryChange(for: CGRect.self) { geometry in
                geometry.frame(in: .named(ReadingCoordinateSpace.name))
            } action: { frame in
                positions.record(frame, roomAbove: roomAbove, ofBlock: blockIdentifier)
            }
            // Its first line's baseline, measured in its own coordinates, which do not move as it scrolls
            // (`NoteViewSpan.firstBaseline`): a view of no size stands on it.
            .background(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                Color.clear.frame(width: 0, height: 0)
                    .onGeometryChange(for: CGFloat.self) { geometry in
                        geometry.frame(in: .named(ReadingPosition.blockCoordinateSpaceName)).minY
                    } action: { firstBaseline in
                        positions.recordFirstBaseline(firstBaseline, ofBlock: blockIdentifier)
                    }
            }
            .coordinateSpace(.named(ReadingPosition.blockCoordinateSpaceName))
            // A block the lazy stack lets go stops reporting, possibly from a frame still
            // across the top after a fast scroll; it is not on screen.
            .onAppear { positions.takeBack(blockIdentifier) }
            .onDisappear { positions.forget(blockIdentifier) }
        } else {
            content
        }
    }
}

/// One Markdown run rendered with Obsidian-like styles and Graphite's link handling.
/// The text is drawn again only when what it shows changes (`ObsidianMarkdownTextContent`).
struct ObsidianMarkdownText: View {
    let markdown: String
    let root: URL
    let textSize: Double
    let navigate: (String, Bool) -> Void
    let scrollToHeading: (String) -> Void

    var body: some View {
        ObsidianMarkdownTextContent(markdown: markdown, root: root, textSize: textSize, navigate: navigate, scrollToHeading: scrollToHeading)
            .equatable()
    }

    /// Graphite's line spacing in reading view without a theme: Textual's own.
    static let graphiteLineSpacing = 0.0

    /// Follows links in rendered Markdown: Wikilinks and note links inside Graphite, files
    /// in the vault by their path, and anything else, such as web pages, with the system.
    /// - Parameter scrollToHeading: Scrolls this view to a heading of its own note; nil
    ///   leaves `#Heading` links to `navigate`.
    /// - Parameter searchTag: Opens a search for a `#tag` the text links; nil where tags are not links.
    /// - Parameter zoomImage: Zooms into an image inside the text, which its link
    ///   (`GraphiteOpenLink.zoomedImageLink(path:)`) asks for; nil leaves the tap alone.
    static func linkAction(root: URL, navigate: @escaping (String, Bool) -> Void, scrollToHeading: ((String) -> Void)?,
                           searchTag: ((String) -> Void)? = nil, zoomImage: ((VaultPath) -> Void)? = nil) -> OpenURLAction {
        OpenURLAction { location in
            if let path = GraphiteOpenLink.zoomedImagePath(of: location) {
                zoomImage?(path)
                return .handled
            }
            if let tag = GraphiteOpenLink.tagName(of: location) {
                searchTag?(tag)
                return .handled
            }
            if let number = GraphiteOpenLink.footnoteNumber(of: location) {
                scrollToHeading?(RenderedFootnote.anchor(for: number))
                return .handled
            }
            if let link = GraphiteOpenLink.target(of: location) {
                // A block (`#^id`) has no scroll target in reading view; following it shows
                // the heading above the block.
                if link.target.hasPrefix("#"), !link.target.hasPrefix("#^"), let scrollToHeading {
                    scrollToHeading(NotePreviewDocument.anchor(forHeading: String(link.target.dropFirst())))
                } else {
                    navigate(link.target, link.isWiki)
                }
                return .handled
            }
            // The guide's "Open the iPad's guide" is one: every link of the scheme was taken for the reading view's own here, and did nothing.
            if OwnLinkOpening.isFollowedInReading(location) { return OwnLinkOpening.follow(location) }
            if location.scheme == GraphiteOpenLink.scheme { return .handled }
            if location.isFileURL {
                // Resolving symbolic links drops `/private` from a path that exists but not from
                // one that does not, so both spellings of each path are compared.
                let rootPaths = Set([root.standardizedFileURL.path, root.standardizedFileURL.resolvingSymlinksInPath().path]).map { path in path + "/" }
                let locationPaths = [location.standardizedFileURL.path, location.standardizedFileURL.resolvingSymlinksInPath().path]
                for locationPath in locationPaths {
                    guard let rootPath = rootPaths.first(where: { rootPath in locationPath.hasPrefix(rootPath) }) else { continue }
                    navigate(String(locationPath.dropFirst(rootPath.count)) + (location.fragment(percentEncoded: false).map { fragment in "#" + fragment } ?? ""), true)
                    break
                }
                return .handled
            }
            return .systemAction
        }
    }
}

/// The text of `ObsidianMarkdownText`, drawn again only when what it shows changes.
private struct ObsidianMarkdownTextContent: View, Equatable {
    let markdown: String
    @Environment(\.displayScale) private var displayScale
    /// How much the note is zoomed: the pictures inside its text grow with it (HUNT-388).
    @Environment(\.embeddedImageZoomScale) private var imageZoomScale
    @Environment(\.noteIcons) private var noteIcons
    @Environment(\.accent) private var accent
    @Environment(\.noteTypography) private var typography
    @Environment(\.noteTheme) private var theme
    @Environment(\.codeColorTheme) private var codeColorTheme
    let root: URL
    let textSize: Double
    let navigate: (String, Bool) -> Void
    let scrollToHeading: (String) -> Void
    @Environment(\.readingIsPrinted) private var isPrinted
    @Environment(\.readingTagSearch) private var tagSearch
    @Environment(\.readingImageActions) private var imageActions
    @Environment(\.readingNoteLinkOpening) private var noteLinkOpening
    @Environment(\.renderedBlockMenuContext) private var renderedBlockMenu
    @Environment(\.textBlockFrameReceiver) private var blockFrameReceiver
    @Environment(\.readingSelectionFormatting) private var selectionFormatting
    @Environment(\.readingNoteBlockIdentifier) private var noteBlockIdentifier

    /// The same text. The closures are left out: their owners make
    /// new ones at every update, which do the same.
    nonisolated static func == (leftText: ObsidianMarkdownTextContent, rightText: ObsidianMarkdownTextContent) -> Bool {
        leftText.markdown == rightText.markdown && leftText.root == rightText.root && leftText.textSize == rightText.textSize
    }

    var body: some View {
        if let numberedEquation {
            numberedEquationView(numberedEquation)
        } else {
            StructuredText(markdown, parser: ObsidianMarkdownParser(baseURL: root, textSize: textSize,
                                                                    themeColors: ReadingThemeColors(theme: theme), accent: accent,
                                                                    linksTags: tagSearch != nil, marksBlockStartLines: blockFrameReceiver != nil))
                // StructuredText parses again only when its text changes, and the parse sizes
                // footnote numbers and colors the theme's links and tags, or the tags in the accent,
                // so a new text size, theme or accent starts a new view.
                .id(textSize)
                .id(theme?.tokens.fingerprint)
                .id(accent)
                .id(tagSearch != nil)
                .id(blockFrameReceiver != nil)
                .font(typography.textSwiftUIFont(size: textSize))
                .foregroundStyle(theme?.textNormal.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(.primary))
                .textual.lineSpacing(.fontScaled(theme?.lineHeight.map { height in max(0, height - 1.2) } ?? ObsidianMarkdownText.graphiteLineSpacing))
                .modifier(ReadingTextPrinting(isPrinted: isPrinted))
                .textual.inlineStyle(inlineStyle)
                .textual.codeBlockStyle(ObsidianCodeBlockStyle(monospaceFont: typography.monospaceSwiftUIFont(size: textSize), theme: theme, codeTheme: codeColorTheme))
                // Code is colored as the editor colors it (`CodeSyntaxColors`).
                .textual.highlighterTheme(CodeSyntaxColors.highlighterTheme(codeTheme: codeColorTheme, noteTheme: theme))
                .textual.codeSegmenter(CodeSyntaxColors.readingSegments)
                .textual.listItemStyle(ObsidianListItemStyle(textSize: textSize, theme: theme))
                .textual.imageAttachmentLoader(VaultImageLoader(root: root, displayScale: displayScale, zoomScale: imageZoomScale,
                                                                iconPictures: noteIcons?.pictures))
                .textual.attachmentScale(imageZoomScale)
                .textual.headingStyle(ObsidianHeadingStyle(theme: theme, typography: typography, textSize: textSize))
                .textual.tableStyle(ObsidianTableStyle(theme: theme))
                .textual.thematicBreakStyle(ObsidianThematicBreakStyle(theme: theme))
                .textual.tableCellStyle(ObsidianTableCellStyle(theme: theme))
                .textual.blockQuoteStyle(ObsidianBlockQuoteStyle(theme: theme))
                .tint(accent)
                .environment(\.openURL, ObsidianMarkdownText.linkAction(root: root, navigate: navigate, scrollToHeading: scrollToHeading,
                                                                        searchTag: tagSearch?.search, zoomImage: imageActions?.viewImage))
                .textual.linkInteractions(TextLinkInteractions.combining([pictureLinkInteractions, noteLinkOpening?.textLinkInteractions,
                                                                                 renderedBlockMenu?.textLinkInteractions]))
                .textual.copiedLinks { location in TextCopiedLink(GraphiteOpenLink.copiedLink(for: location)) }
                .textual.selectionMenu(selectionMenu)
        }
    }

    /// Highlighting and formatting the selected text, in the reading view of a note.
    private var selectionMenu: TextSelectionMenu? {
        guard let selectionFormatting, let noteBlockIdentifier else { return nil }
        return TextSelectionMenu { selection in
            let entries = selectionFormatting.entries(for: .init(before: selection.before, selected: selection.selected, after: selection.after),
                                                      inBlock: noteBlockIdentifier, endSelection: selection.endSelection)
            #if canImport(UIKit)
            return entries.map { entry in entry.menuElement() }
            #else
            return NSMenu.menuItems(for: entries)
            #endif
        }
    }

    /// A numbered equation on a line of its own.
    private func numberedEquationView(_ equation: NumberedEquation) -> some View {
        NumberedEquationView(equation: equation, textSize: textSize)
            .textual.selectedWithAllTexts()
            // For the links of an `\href`.
            .tint(accent)
            .environment(\.openURL, ObsidianMarkdownText.linkAction(root: root, navigate: navigate, scrollToHeading: scrollToHeading))
    }

    /// The menu and ⌘-click of the pictures in the text. On the iPad a rendered block of Live
    /// Preview has its own menu, which offers them; a second menu on the same long press would
    /// compete with it. On the Mac the text's menu is the one a secondary click on text shows.
    private var pictureLinkInteractions: TextLinkInteractions? {
        #if canImport(UIKit)
        imageActions?.textLinkInteractions(offersMenu: renderedBlockMenu == nil)
        #else
        imageActions?.textLinkInteractions()
        #endif
    }

    /// Links in the accent, and inline code in the monospace font. SF Mono keeps Textual's
    /// own code style, which follows a heading's size; another family is set as a font. The
    /// code's rounded background is the parser's (`drawInlineCodeAsChips`).
    private var inlineStyle: InlineStyle {
        // With a theme, the parser colors each link (internal, unresolved, external) and tag.
        var linkedStyle = theme == nil ? InlineStyle.default.link(.foregroundColor(accent)) : InlineStyle.default.link(KeptTextProperty())
        if theme?.linksAreUnderlined == true { linkedStyle = InlineStyle.default.link(.underlineStyle(.single)) }
        // The theme's bold and italic colors.
        if let boldColor = theme?.boldColor { linkedStyle = linkedStyle.strong(.fontWeight(.semibold), .foregroundColor(Color(boldColor))) }
        if let italicColor = theme?.italicColor { linkedStyle = linkedStyle.emphasis(.italic, .foregroundColor(Color(italicColor))) }
        guard case .installed = typography.monospaceFamily else { return linkedStyle }
        return linkedStyle.code(.font(typography.monospaceSwiftUIFont(size: textSize)), .fontScale(0.94))
    }


    /// The display formula with equation numbers that is all of the text, which is laid
    /// out with its numbers at the right of the column. One the typesetter cannot draw is
    /// left to the Markdown renderer, which shows it as its source.
    private var numberedEquation: NumberedEquation? {
        guard let equation = ReadingMathPreparation.numberedEquation(aloneIn: markdown), NumberedEquationView.canDraw(equation, textSize: textSize) else { return nil }
        return equation
    }

}

/// Opens a search for a tag the reading view's text links. Equal for the same provider: its
/// owner makes a new closure at every update, and an environment value that compared unequal
/// each time would draw the reading view's text again with it.
struct ReadingTagSearch: Equatable {
    let providerIdentity: ObjectIdentifier
    let search: (String) -> Void

    static func == (leftSearch: ReadingTagSearch, rightSearch: ReadingTagSearch) -> Bool {
        leftSearch.providerIdentity == rightSearch.providerIdentity
    }
}

extension EnvironmentValues {
    /// Opens a search for a tag the reading view's text links; nil where tags are not links.
    @Entry var readingTagSearch: ReadingTagSearch? = nil
}

extension EnvironmentValues {
    /// Whether the reading view's text is drawn into a PDF, which cannot hold platform views:
    /// the text is then not selectable, and code and wide tables wrap instead of scrolling.
    @Entry var readingIsPrinted = false
}

/// A reading text on screen (selectable, wide content scrolling) or printed. The choice is
/// made once for a whole view hierarchy and never changes in it, so the two branches never
/// replace each other's text. On paper a display formula wider than the column keeps its
/// line and is scaled down to the column, as a wide picture is: broken into lines, a long
/// derivation came apart at odd places, and measured again at the width it had been broken
/// to, it narrowed into a column of fragments.
private struct ReadingTextPrinting: ViewModifier {
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    let isPrinted: Bool

    func body(content: Content) -> some View {
        if isPrinted {
            content.textual.textSelection(.disabled).textual.overflowMode(.wrap)
                .textual.mathProperties(MathProperties(wideDisplayMath: .scaledToFit))
        } else {
            // On a screen, a big table has views only for the rows near what can be seen of it. VoiceOver knows a row by its
            // views, and read a table no further than those, so it gets every row.
            content.textual.textSelection(.enabled).textual.tableRowsOnDemand(!isVoiceOverEnabled)
        }
    }
}

struct KeptTextProperty: TextProperty {
    func apply(in attributes: inout AttributeContainer, environment: TextEnvironmentValues) {}
}

/// The theme's colors the reading view's parser gives runs: links by kind, tags, highlights.
struct ReadingThemeColors: Hashable {
    let link: Color
    let unresolvedLink: Color
    let externalLink: Color
    let tag: Color?
    let tagBackground: Color?
    let highlight: Color
    let highlightText: Color?
    /// The background of inline code.
    let codeBackground: Color?
    /// Tag pills and highlights with the theme's corners and border, at a 16-point text
    /// size; `parser.textSize` scales them.
    let tagRadius: Double
    let tagBorder: Color?
    let tagBorderWidth: Double
    let highlightRadius: Double

    /// Nil without a theme, so the reading view keeps Graphite's own colors.
    init?(theme: NoteThemeStyle?) {
        guard let theme else { return nil }
        highlightText = theme.highlightTextColor.map { color in Color(color) }
        codeBackground = theme.codeBackground.map { color in Color(color) }
        // Graphite's tags are pills, as Obsidian's are by default.
        tagRadius = theme.tagRadius ?? Double(NoteThemeStyle.pillRadius)
        tagBorder = theme.tagBorderColor.map { color in Color(color) }
        tagBorderWidth = theme.tagBorderWidth ?? 0
        highlightRadius = theme.highlightRadius ?? 0
        let link = theme.linkColor ?? theme.accent
        self.link = link.map { color in Color(color) } ?? .accentColor
        unresolvedLink = (theme.unresolvedLinkColor ?? link).map { color in Color(color) } ?? .accentColor
        externalLink = (theme.externalLinkColor ?? link).map { color in Color(color) } ?? .accentColor
        tag = (theme.tagColor ?? theme.accent).map { color in Color(color) }
        tagBackground = theme.tagBackground.map { color in Color(color) }
        highlight = theme.highlightBackground.map { color in Color(color) } ?? Color.yellow.opacity(0.35)
    }
}

/// Makes the note's blocks one for Select All, and gives a copy of them their text.
struct ReadingSelectAll: ViewModifier {
    let blocks: [RenderedBlock]
    let root: URL
    @Environment(\.drawsCalloutLayouts) private var drawsCalloutLayouts
    @Environment(\.communityPluginCodeBlocks) private var pluginCodeBlocks

    func body(content: Content) -> some View {
        let copy = ReadingWholeNoteCopy(root: root, drawsCalloutLayouts: drawsCalloutLayouts, pluginsDrawCodeBlocks: pluginCodeBlocks != nil)
        content.textual.selectsAllTexts { [blocks] in await copy.copiedText(of: blocks) }
    }
}

extension ReadingWholeNoteCopy {
    /// Parsed block by block, giving way to the rest of the app between them; the note is not parsed whole while it is read.
    @MainActor func copiedText(of blocks: [RenderedBlock]) async -> CopiedText {
        // The size only sizes footnote numbers, which a copy leaves out.
        let parser = ObsidianMarkdownParser(baseURL: root, textSize: GraphitePreferences.smallestNoteTextSize)
        var plainTexts: [String] = []
        var htmlTexts: [String] = []
        for markdown in markdownTexts(of: blocks) {
            await Task.yield()
            if Task.isCancelled { break }
            guard let copied = try? CopiedText(markup: markdown, parser: parser, copiedLinks: { location in // Unreadable: shown as nothing too.
                TextCopiedLink(GraphiteOpenLink.copiedLink(for: location))
            }) else { continue }
            let plainText = copied.plainText.trimmingCharacters(in: .newlines)
            guard !plainText.isEmpty else { continue }
            plainTexts.append(plainText)
            htmlTexts.append(copied.html)
        }
        return CopiedText(plainText: plainTexts.joined(separator: "\n\n"), html: htmlTexts.joined(separator: "\n"))
    }
}

/// A heading in the outline: its words, and its formulas drawn as in the note.
struct OutlineHeadingText: View {
    let parts: [HeadingShownText.Part]

    var body: some View {
        let text = HeadingShownText.text(of: parts)
        if parts.allSatisfy({ part in if case .words = part { true } else { false } }) {
            Text(text)
        } else {
            InlineText(text, parser: OutlineHeadingParser(parts: parts))
        }
    }
}

/// Gives the outline a heading's parts: only its formulas are markup, so a heading that starts with `1.` is no list.
struct OutlineHeadingParser: MarkupParser {
    let parts: [HeadingShownText.Part]

    func attributedString(for _: String) throws -> AttributedString {
        let formulaParser = ObsidianMarkdownParser(baseURL: nil, textSize: GraphitePreferences.smallestNoteTextSize)
        return try parts.reduce(into: AttributedString()) { heading, part in
            switch part {
            case .words(let words):
                heading += AttributedString(words)
            case .formula(let latex):
                let markdown = ReadingBlockText.readingText("$" + latex + "$", colorsEnabled: false, paletteHexByName: [:], usesStrictLineBreaks: true)
                var formula = try formulaParser.attributedString(for: markdown)
                formula.presentationIntent = nil
                heading += formula
            }
        }
    }
}

struct ObsidianMarkdownParser: MarkupParser {
    let baseURL: URL?
    let textSize: Double
    /// The vault theme's colors, or nil for Graphite's.
    var themeColors: ReadingThemeColors? = nil
    /// The color of a `#tag` and of its pill when the theme gives none.
    var accent: Color = .accentColor
    /// Whether a `#tag` is a link, which opens a search for the tag.
    var linksTags = false
    /// Whether each top-level block is marked with the line of `input` it starts at (`TextBlockStartLineAttribute`), for
    /// the reading view to tell where its paragraphs are drawn (`ReadingPosition.partFrameReceiver`).
    var marksBlockStartLines = false

    func attributedString(for input: String) throws -> AttributedString {
        // The Markdown parser recurses once per nesting level; a note nested deeper than
        // this would exhaust the stack (see MarkdownNesting), so it is shown as plain text.
        if MarkdownNesting.exceedsSafeDepth(input) { return AttributedString(input) }
        // A numbered formula that is a block of its own is drawn by `NumberedEquationView`;
        // one that reaches here is among other text, and takes its numbers after its rows.
        // A table row of empty cells, as the "+" strip adds, is drawn too (`MarkdownTableEmptyRows`).
        // The markers are framed as punctuation, so bold beside them parses as beside Obsidian's syntax.
        let markdown = ReadingMarkerPunctuation.framing(MarkdownTableEmptyRows.keepingEmptyRows(in: ReadingMathPreparation.inliningEquationNumbers(in: input)))
        var attributed = try markdownParser(for: markdown, preparedFrom: input).attributedString(for: markdown)
        ReadingMarkerPunctuation.removingFrames(from: &attributed)
        if input.unicodeScalars.contains(ReadingMarkers.expandedFormulaStartScalar) { Self.removeExpandedFormulas(from: &attributed) }
        Self.applyNoteColorMarkers(to: &attributed)
        Self.applyFontScaleMarkers(to: &attributed)
        // Lines of an icon and a link stay on one line, cut with an ellipsis in a narrow column, as Notion's.
        for range in ReadingIconLinkLines.paragraphRanges(in: attributed) { attributed[range][TruncatedLinesAttribute.self] = true }
        let themeColors = themeColors, textSize = textSize
        Self.applyMarkers(start: ReadingMarkers.underlineStartMarker, hexEnd: nil, end: ReadingMarkers.underlineEndMarker, to: &attributed) { _, range, text in
            text[range].underlineStyle = .single
        }
        if input.unicodeScalars.contains(where: ReadingLinkTextStyles.startScalars.contains) { Self.applyLinkTextStyles(to: &attributed) }
        Self.applyHighlightMarkers(to: &attributed, themeColors: themeColors, textSize: textSize)
        // A footnote reference is found by its link, not by markers around its number: the
        // references are added to the note's text before `ReadingMarkers` escapes it,
        // so markers added there would be escaped as the note's own characters.
        var footnoteReferenceRanges: [Range<AttributedString.Index>] = []
        for (link, range) in attributed.runs[\.link] where link.flatMap(GraphiteOpenLink.footnoteNumber(of:)) != nil {
            footnoteReferenceRanges.append(range)
        }
        for range in footnoteReferenceRanges {
            attributed[range].font = .system(size: max(textSize * 0.7, GraphitePreferences.smallestNoteTextSize), weight: .semibold)
            attributed[range].baselineOffset = textSize * 0.35
        }
        if let themeColors { Self.applyThemeColors(themeColors, textSize: textSize, to: &attributed) }
        let codeBackground = themeColors?.codeBackground ?? Color(MarkdownTextStyler.codeBackgroundColor)
        Self.drawInlineCodeAsChips(in: &attributed, background: codeBackground, textSize: textSize)
        styleTags(in: &attributed)
        replaceTaskMarkers(in: &attributed)
        Self.replaceLineBreakMarkers(in: &attributed)
        Self.restoreEscapedCharacters(in: &attributed)
        if let baseURL { Self.linkImagesToTheirZoom(in: &attributed, root: baseURL) }
        return attributed
    }

    /// Of a formula the typesetter cannot draw, leaves the source as the note has it, without the LaTeX it was to be drawn from.
    private static func removeExpandedFormulas(from text: inout AttributedString) {
        applyMarkers(start: ReadingMarkers.expandedFormulaStartMarker, hexEnd: ReadingMarkers.expandedFormulaEndMarker,
                     end: ReadingMarkers.expandedFormulaEndMarker, to: &text) { _, _, _ in }
    }

    /// The bold, italic, struck-through and code text inside links, marked before the parse (`ReadingLinkTextStyles`).
    private static func applyLinkTextStyles(to text: inout AttributedString) {
        let intents: [(ReadingLinkTextStyles.Style, InlinePresentationIntent)] = [
            (.bold, .stronglyEmphasized), (.italic, .emphasized), (.strikethrough, .strikethrough), (.code, .code),
        ]
        for (style, intent) in intents {
            applyMarkers(start: style.startMarker, hexEnd: nil, end: style.endMarker, to: &text) { _, range, text in
                let runs = text[range].runs.map { run in (range: run.range, intent: run.inlinePresentationIntent ?? []) }
                for run in runs { text[run.range].inlinePresentationIntent = run.intent.union(intent) }
            }
        }
    }

    /// The parser of `markdown`, prepared from `input`: it marks each block's start line (`TextBlockStartLineAttribute`)
    /// when asked to, and only while the prepared text has the lines it was given, which are the lines the block knows.
    private func markdownParser(for markdown: String, preparedFrom input: String) -> AttributedStringMarkdownParser {
        let marksLines = marksBlockStartLines && Self.lineCount(of: markdown) == Self.lineCount(of: input)
        return AttributedStringMarkdownParser(baseURL: baseURL, syntaxExtensions: [.math(drawnAs: ReadingMathPreparation.drawnLatex,
                                                                                                writtenAs: ReadingMathPreparation.writtenLatex)],
                                              marksBlockStartLines: marksLines)
    }

    static func lineCount(of text: String) -> Int {
        text.utf8.reduce(1) { count, byte in byte == UInt8(ascii: "\n") ? count + 1 : count }
    }

    /// Gives each image of the vault inside text that is not already a link's text, and is not
    /// an audio file's player, a link that zooms into it (`GraphiteOpenLink.zoomedImageLink(path:)`). Textual draws such an image
    /// in the text, which takes every tap and follows only links. The Markdown cannot say it:
    /// an image written inside a link (`[![a](b.png)](c)`) loses its image when parsed.
    static func linkImagesToTheirZoom(in text: inout AttributedString, root: URL) {
        // Resolving the root's links reads the file system: only for a text with a picture of a file.
        guard text.runs.contains(where: { run in run.link == nil && run.imageURL?.isFileURL == true }) else { return }
        let rootPaths = Set([root.standardizedFileURL.path, root.standardizedFileURL.resolvingSymlinksInPath().path]).map { path in path + "/" }
        var zoomLinks: [(Range<AttributedString.Index>, URL)] = []
        for run in text.runs where run.link == nil {
            // An audio file's player takes its own clicks.
            guard let imageURL = run.imageURL, imageURL.isFileURL, !InlineAudioAttachment.isAudio(imageURL) else { continue }
            let imagePath = imageURL.standardizedFileURL.path
            guard let rootPath = rootPaths.first(where: { rootPath in imagePath.hasPrefix(rootPath) }),
                  let path = try? VaultPath(String(imagePath.dropFirst(rootPath.count))), // Not a vault path: no zoom.
                  let zoomLink = GraphiteOpenLink.zoomedImageLink(path: path) else { continue }
            zoomLinks.append((run.range, zoomLink))
        }
        for (range, zoomLink) in zoomLinks { text[range].link = zoomLink }
    }

    /// Links in the theme's colors by kind, as Obsidian draws internal, unresolved and external
    /// links, and `#tags` in its tag color.
    static func applyThemeColors(_ colors: ReadingThemeColors, textSize: Double, to text: inout AttributedString) {
        var linkRuns: [(Range<AttributedString.Index>, Color)] = []
        for (link, range) in text.runs[\.link] {
            guard let link else { continue }
            let color: Color
            if link.scheme == GraphiteOpenLink.scheme {
                color = GraphiteOpenLink.isUnresolved(link) ? colors.unresolvedLink : colors.link
            } else if link.isFileURL {
                color = colors.link
            } else {
                color = colors.externalLink
            }
            linkRuns.append((range, color))
        }
        for (range, color) in linkRuns { text[range].foregroundColor = color }
    }

    /// Inline code on a rounded tint of the theme's code background, a little wider than its text, as Obsidian and Notion
    /// draw it (Obsidian's 4-pixel corners at 16-point text). The character before and the one after the code are kerned
    /// by the tint's overhang, so the tint keeps a whole space from the text beside it. Code already on a highlight keeps
    /// the highlight.
    static func drawInlineCodeAsChips(in text: inout AttributedString, background: Color, textSize: Double) {
        var codeOffsets: [Range<Int>] = []
        for run in text.runs where run.inlinePresentationIntent?.contains(.code) == true && run[RoundedRunBackgroundAttribute.self] == nil {
            let start = text.characters.distance(from: text.startIndex, to: run.range.lowerBound)
            codeOffsets.append(start..<(start + text.characters.distance(from: run.range.lowerBound, to: run.range.upperBound)))
        }
        guard !codeOffsets.isEmpty else { return }
        let overhang = NoteThemeStyle.scaled(2, textSize: textSize)
        let chip = RoundedRunBackground(color: background, cornerRadius: NoteThemeStyle.scaled(4, textSize: textSize), horizontalPadding: overhang)
        let characterCount = text.characters.count
        func range(_ offsets: Range<Int>) -> Range<AttributedString.Index> {
            text.characters.index(text.startIndex, offsetBy: offsets.lowerBound)..<text.characters.index(text.startIndex, offsetBy: offsets.upperBound)
        }
        for offsets in codeOffsets {
            text[range(offsets)][RoundedRunBackgroundAttribute.self] = chip
            for neighbour in [offsets.lowerBound - 1, offsets.upperBound] where neighbour >= 0 && neighbour < characterCount {
                let neighbourRange = range(neighbour..<(neighbour + 1))
                if text.characters[neighbourRange.lowerBound] != "\n", text[neighbourRange][RoundedRunBackgroundAttribute.self] == nil {
                    text[neighbourRange].kern = overhang
                }
            }
        }
    }

    /// Whether a run is HTML, a tag in a sentence or a block of it. Its text is the tag as written, so a `#ccc` in a
    /// frame's `style` is not a tag, as in Obsidian, where the HTML is drawn and never read for tags.
    private static func isHTML(_ run: AttributedString.Runs.Run) -> Bool {
        run.inlinePresentationIntent?.intersection([.inlineHTML, .blockHTML]).isEmpty == false
    }

    /// Whether a run is code, in a span or a block.
    private static func isCode(_ run: AttributedString.Runs.Run) -> Bool {
        if run.inlinePresentationIntent?.contains(.code) == true { return true }
        return run.presentationIntent?.components.contains { component in
            if case .codeBlock = component.kind { return true }
            return false
        } == true
    }

    /// `#tags` as the accent's (or the theme's) pill, a link to a search for the tag when
    /// the reading view can open one. A tag in code, in HTML or in a link is text.
    private func styleTags(in text: inout AttributedString) {
        guard text.characters.contains("#") else { return }
        let tagColor = themeColors?.tag ?? accent
        let tagBackground = themeColors == nil ? accent.opacity(0.14) : themeColors?.tagBackground
        let tagRadius = themeColors?.tagRadius ?? Double(NoteThemeStyle.pillRadius)
        // Paragraphs and list items follow one another with no character between them, so the tags are found in each
        // on its own: across the whole text a tag ending one paragraph took the first word of the next, and
        // `#project/alpha` above `Filed for the week.` linked a search for `project/alphaFiled`.
        var tags: [(characterOffset: Int, characterCount: Int, name: String)] = []
        for (_, paragraphRange) in text.runs[\.presentationIntent] {
            let paragraph = String(text[paragraphRange].characters)
            guard paragraph.contains("#") else { continue }
            let paragraphOffset = text.characters.distance(from: text.startIndex, to: paragraphRange.lowerBound)
            let nsParagraph = paragraph as NSString
            for match in TagSyntax.pattern.matches(in: paragraph, range: NSRange(location: 0, length: nsParagraph.length)) {
                guard let stringRange = Range(match.range, in: paragraph) else { continue }
                tags.append((paragraphOffset + paragraph.distance(from: paragraph.startIndex, to: stringRange.lowerBound),
                             paragraph.distance(from: stringRange.lowerBound, to: stringRange.upperBound),
                             nsParagraph.substring(with: match.range(at: 1))))
            }
        }
        for tag in tags {
            // Found again from its offset after each change of attributes, which leaves the characters as they are.
            let lower = text.characters.index(text.startIndex, offsetBy: tag.characterOffset)
            let range = lower..<text.characters.index(lower, offsetBy: tag.characterCount)
            guard !text[range].runs.contains(where: { run in run.link != nil || Self.isCode(run) || Self.isHTML(run) }) else { continue }
            text[range].foregroundColor = tagColor
            // A pill: the background, corners and border, narrow enough that the space between
            // two tags still shows between their pills.
            if tagBackground != nil || themeColors?.tagBorder != nil {
                text[range][RoundedRunBackgroundAttribute.self] = RoundedRunBackground(
                    color: tagBackground ?? .clear, cornerRadius: NoteThemeStyle.scaled(tagRadius, textSize: textSize),
                    horizontalPadding: NoteThemeStyle.scaled(1.5, textSize: textSize), borderColor: themeColors?.tagBorder,
                    borderWidth: CGFloat(themeColors?.tagBorderWidth ?? 0))
            }
            if linksTags, let destination = URL(string: GraphiteOpenLink.tagDestination(name: tag.name)) {
                text[range].link = destination
            }
        }
    }

    /// A task marked at the start of a list item becomes that item's checkbox, which
    /// `ObsidianListItemStyle` draws in place of the bullet; a completed task's text is
    /// dimmed and struck through, as in Obsidian. A task marked anywhere else, as in an
    /// indented code block or a table cell, is not a task and reads as the note has it.
    ///
    /// A long task list is one block, so this makes one pass over the text rather than
    /// searching it again for each task.
    private func replaceTaskMarkers(in text: inout AttributedString) {
        guard text.unicodeScalars.contains(where: ReadingTasks.isTaskMarker) else { return }
        struct TaskParagraph {
            let task: ReadingTasks.MarkedTask
            let markerIndex: AttributedString.Index
            /// Where the task's text starts, after the marked task and the space that follows it.
            let contentStart: AttributedString.Index
            let end: AttributedString.Index
        }
        var taskParagraphs: [TaskParagraph] = []
        var previousListItem: PresentationIntent.IntentType?
        for (presentationIntent, paragraphRange) in text.runs[\.presentationIntent] {
            let components = presentationIntent?.components ?? []
            // The first paragraph of a list item: a paragraph inside an item other than the
            // one the paragraph before it is in.
            let listItem = components.count > 1 && components[0].kind == .paragraph && Self.isListItem(components[1]) ? components[1] : nil
            defer { previousListItem = components.first(where: Self.isListItem) }
            guard let listItem, listItem != previousListItem,
                  let markedTask = ReadingTasks.markedTask(at: paragraphRange.lowerBound, in: text.unicodeScalars[paragraphRange]) else { continue }
            var contentStart = markedTask.end
            while contentStart < paragraphRange.upperBound, text.unicodeScalars[contentStart].properties.isWhitespace { contentStart = text.unicodeScalars.index(after: contentStart) }
            taskParagraphs.append(TaskParagraph(task: markedTask.task, markerIndex: paragraphRange.lowerBound, contentStart: contentStart, end: paragraphRange.upperBound))
        }
        for paragraph in taskParagraphs where paragraph.task.isChecked && paragraph.contentStart < paragraph.end {
            text[paragraph.contentStart..<paragraph.end].strikethroughStyle = .single
            text[paragraph.contentStart..<paragraph.end].foregroundColor = .secondary
        }
        var replaced = AttributedString()
        var sliceStart = text.startIndex
        var remainingTaskParagraphs = taskParagraphs[...]
        for markerIndex in text.unicodeScalars.indices where markerIndex >= sliceStart && ReadingTasks.isTaskMarker(text.unicodeScalars[markerIndex]) {
            guard let markedTask = ReadingTasks.markedTask(at: markerIndex, in: text.unicodeScalars) else { continue }
            replaced.append(text[sliceStart..<markerIndex])
            var attributes = text[markerIndex..<markedTask.end].runs.first?.attributes ?? AttributeContainer()
            if let paragraph = remainingTaskParagraphs.first, paragraph.markerIndex == markerIndex {
                remainingTaskParagraphs.removeFirst()
                attributes[AttributeScopes.TextualAttributes.AttachmentAttribute.self] = AnyAttachment(TaskCheckboxAttachment(task: paragraph.task))
                attributes[ReadingTaskAttribute.self] = paragraph.task
                replaced.append(AttributedString("\u{FFFC}", attributes: attributes))
                sliceStart = paragraph.contentStart
            } else {
                replaced.append(AttributedString(markedTask.task.sourceText, attributes: attributes))
                sliceStart = markedTask.end
            }
        }
        replaced.append(text[sliceStart..<text.endIndex])
        text = replaced
    }

    private static func isListItem(_ intent: PresentationIntent.IntentType) -> Bool {
        if case .listItem = intent.kind { return true }
        return false
    }

    /// A `<br>` of the note, written as the marker, is a line break within its paragraph or cell.
    private static func replaceLineBreakMarkers(in text: inout AttributedString) {
        guard let marker = ReadingMarkers.lineBreakMarker.unicodeScalars.first, text.unicodeScalars.contains(marker) else { return }
        var replaced = AttributedString()
        var sliceStart = text.startIndex
        for markerIndex in text.unicodeScalars.indices where text.unicodeScalars[markerIndex] == marker {
            let markerEnd = text.unicodeScalars.index(after: markerIndex)
            replaced.append(text[sliceStart..<markerIndex])
            var attributes = text[markerIndex..<markerEnd].runs.first?.attributes ?? AttributeContainer()
            attributes.inlinePresentationIntent = .lineBreak
            // The line separator is the character a Markdown hard line break is made of.
            replaced.append(AttributedString("\u{2028}", attributes: attributes))
            sliceStart = markerEnd
        }
        replaced.append(text[sliceStart..<text.endIndex])
        text = replaced
    }

    /// Puts back the private-use characters of the note that `ReadingMarkers` kept
    /// apart from the markers, once the markers are gone.
    private static func restoreEscapedCharacters(in text: inout AttributedString) {
        guard text.unicodeScalars.contains(ReadingMarkers.escapeLead) else { return }
        var restored = AttributedString()
        var sliceStart = text.startIndex
        var scalarIndex = text.unicodeScalars.startIndex
        while scalarIndex < text.unicodeScalars.endIndex {
            let nextIndex = text.unicodeScalars.index(after: scalarIndex)
            guard text.unicodeScalars[scalarIndex] == ReadingMarkers.escapeLead, nextIndex < text.unicodeScalars.endIndex,
                  let original = ReadingMarkers.original(ofStandIn: text.unicodeScalars[nextIndex]) else {
                scalarIndex = nextIndex
                continue
            }
            let escapeEnd = text.unicodeScalars.index(after: nextIndex)
            restored.append(text[sliceStart..<scalarIndex])
            let attributes = text[scalarIndex..<escapeEnd].runs.first?.attributes ?? AttributeContainer()
            restored.append(AttributedString(String(original), attributes: attributes))
            sliceStart = escapeEnd
            scalarIndex = escapeEnd
        }
        restored.append(text[sliceStart..<text.endIndex])
        text = restored
    }

    /// Applies attributes between paired markers (outer first, so inner ones win), then
    /// removes the markers.
    ///
    /// Markers are single scalars and are found as scalars: a marker followed by a combining
    /// mark, as in `==\u{0301}e==`, is one Character with it.
    /// Highlights on their colour: a plain one on the theme's (yellow without a theme), with its rounded ends and text colour;
    /// a coloured one (`==🔴text==`) on its emoji's colour, with the theme's rounded ends.
    private static func applyHighlightMarkers(to attributed: inout AttributedString, themeColors: ReadingThemeColors?, textSize: Double) {
        applyMarkers(start: ReadingMarkers.highlightStartMarker, hexEnd: nil, end: ReadingMarkers.highlightEndMarker, to: &attributed) { _, range, text in
            // Not `backgroundColor`: SwiftUI draws that for a run's text, and a formula in the
            // highlight is a placeholder image, so the highlight had a gap behind it.
            guard let themeColors else {
                text[range][RoundedRunBackgroundAttribute.self] = RoundedRunBackground(color: Color.yellow.opacity(0.35), cornerRadius: 0, horizontalPadding: 0)
                return
            }
            // The theme's highlight, with its rounded ends and text color.
            text[range][RoundedRunBackgroundAttribute.self] = RoundedRunBackground(
                color: themeColors.highlight, cornerRadius: NoteThemeStyle.scaled(themeColors.highlightRadius, textSize: textSize), horizontalPadding: 1)
            if let highlightText = themeColors.highlightText { text[range].foregroundColor = highlightText }
        }
        applyMarkers(start: ReadingMarkers.coloredHighlightStartMarker, hexEnd: ReadingMarkers.colorHexEndMarker,
                     end: ReadingMarkers.coloredHighlightEndMarker, to: &attributed) { colorName, range, text in
            // The theme's text colour is for its own highlight colour, so the text keeps the note's.
            guard let color = HighlightColor(rawValue: colorName) else { return }
            text[range][RoundedRunBackgroundAttribute.self] = RoundedRunBackground(
                color: Color(color.background), cornerRadius: NoteThemeStyle.scaled(themeColors?.highlightRadius ?? 0, textSize: textSize),
                horizontalPadding: themeColors == nil ? 0 : 1)
        }
    }

    private static func applyMarkers(start: Character, hexEnd: Character?, end: Character, to text: inout AttributedString,
                                     apply: (String, Range<AttributedString.Index>, inout AttributedString) -> Void) {
        guard let startMarker = start.unicodeScalars.first, let endMarker = end.unicodeScalars.first else { return }
        let hexEndMarker = hexEnd?.unicodeScalars.first
        let scalars = Array(text.unicodeScalars)
        guard scalars.contains(startMarker) else { return }
        var openings: [(contentStartOffset: Int, colorToken: String)] = []
        var ranges: [(start: Int, end: Int, colorToken: String)] = []
        var offset = 0
        while offset < scalars.count {
            let scalar = scalars[offset]
            if scalar == startMarker {
                var colorToken = ""
                var contentStart = offset + 1
                if let hexEndMarker, let hexEndOffset = scalars[(offset + 1)...].firstIndex(of: hexEndMarker) {
                    colorToken = String(String.UnicodeScalarView(scalars[(offset + 1)..<hexEndOffset]))
                    contentStart = hexEndOffset + 1
                }
                openings.append((contentStart, colorToken))
                offset = contentStart
                continue
            }
            if scalar == endMarker, let opening = openings.popLast() {
                ranges.append((opening.contentStartOffset, offset, opening.colorToken))
            }
            offset += 1
        }
        for range in ranges.sorted(by: { firstRange, secondRange in firstRange.start < secondRange.start }) where range.end > range.start {
            let lowerBound = text.unicodeScalars.index(text.unicodeScalars.startIndex, offsetBy: range.start)
            let upperBound = text.unicodeScalars.index(text.unicodeScalars.startIndex, offsetBy: range.end)
            apply(range.colorToken, lowerBound..<upperBound, &text)
        }
        // Remove marker scalars (and any hex between start and hex end), last first.
        var removalOffsets: [Range<Int>] = []
        offset = 0
        while offset < scalars.count {
            if scalars[offset] == startMarker {
                let hexEndOffset = hexEndMarker.flatMap { hexEndMarker in scalars[(offset + 1)...].firstIndex(of: hexEndMarker) } ?? offset
                removalOffsets.append(offset..<(hexEndOffset + 1))
                offset = hexEndOffset + 1
                continue
            }
            if scalars[offset] == endMarker { removalOffsets.append(offset..<(offset + 1)) }
            offset += 1
        }
        for removal in removalOffsets.reversed() {
            let lowerBound = text.unicodeScalars.index(text.unicodeScalars.startIndex, offsetBy: removal.lowerBound)
            let upperBound = text.unicodeScalars.index(text.unicodeScalars.startIndex, offsetBy: removal.upperBound)
            text.removeSubrange(lowerBound..<upperBound)
        }
    }
}

/// List items as in Obsidian: a task's checkbox takes the place of its bullet.
struct ObsidianListItemStyle: StructuredText.ListItemStyle {
    let textSize: Double
    /// The vault's theme: the bullet and number color.
    var theme: NoteThemeStyle? = nil

    func makeBody(configuration: Configuration) -> some View {
        let task = configuration.content.runs.first?[ReadingTaskAttribute.self]
        HStack(alignment: .firstLineCenter, spacing: textSize * 0.5) {
            if let task {
                ReadingTaskCheckbox(task: task, label: Self.firstParagraphText(of: configuration.content), pointSize: textSize)
            } else {
                configuration.marker
                    .foregroundStyle(theme?.listMarkerColor.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(.primary))
            }
            configuration.block
        }
        // The checkbox sits where the bullet would be.
        .padding(.leading, task != nil ? textSize * 0.55 : 0)
    }

    /// The text of a list item's first paragraph, without the items nested under it.
    private static func firstParagraphText(of content: AttributedSubstring) -> String {
        guard let firstParagraph = content.runs[\.presentationIntent].first(where: { _ in true }) else { return "" }
        return String(content[firstParagraph.1].characters).replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension VerticalAlignment {
    /// The vertical center of a view's first line of text, which keeps list markers level
    /// with the first line of a wrapped item.
    private enum FirstLineCenterAlignment: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat {
            (context.height - (context[.lastTextBaseline] - context[.firstTextBaseline])) / 2
        }
    }

    static let firstLineCenter = VerticalAlignment(FirstLineCenterAlignment.self)
}

/// Stands in the text for a task's checkbox, which `ObsidianListItemStyle` draws where the
/// item's bullet would be. Nothing is drawn for it; copied text has the checkbox as written.
struct TaskCheckboxAttachment: Attachment {
    let task: ReadingTasks.MarkedTask

    var selectionStyle: AttachmentSelectionStyle { .text }
    var description: String { task.sourceText + " " }

    var body: some View { EmptyView() }

    /// As little room as an attachment can take: for one of no size, the text shows the
    /// picture of a missing image.
    func sizeThatFits(_ proposal: ProposedViewSize, in environment: TextEnvironmentValues) -> CGSize { CGSize(width: 1, height: 1) }
}

extension Color {
    /// `#rrggbb` or `#rrggbbaa`, as stored by the Colors syntax.
    init?(graphiteHex hex: String) {
        guard let canonical = TextColorMarkup.canonicalHex(hex) else { return nil }
        let digits = Array(canonical.dropFirst())
        func component(_ position: Int) -> Double { Double(Int(String(digits[position..<position + 2]), radix: 16) ?? 0) / 255 }
        self.init(.sRGB, red: component(0), green: component(2), blue: component(4), opacity: digits.count == 8 ? component(6) : 1)
    }
}

// MARK: Obsidian-like styles

/// Code blocks as the editor draws them (`CodeBlockLineDecoration`), in the vault's
/// monospace font: one box with a one-point border, the language at its top right,
/// and the code inset from its edges. The default style's `.monospaced()` would leave a
/// chosen text font in place for code.
struct ObsidianCodeBlockStyle: StructuredText.CodeBlockStyle {
    let monospaceFont: Font
    /// The vault's theme: its code background and text color, corners and border.
    var theme: NoteThemeStyle? = nil
    /// The code theme, whose box and text colors win over the vault theme's.
    var codeTheme = CodeColorTheme.obsidian

    @MainActor
    func makeBody(configuration: Configuration) -> some View {
        let language = configuration.languageHint.map { hint in MarkdownFenceSyntax.language(ofInfo: hint) } ?? ""
        let cornerRadius = CodeSyntaxColors.blockCornerRadius(theme: theme)
        let palette = CodeSyntaxColors.palette(codeTheme: codeTheme, noteTheme: theme)
        Overflow {
            configuration.label
                .font(monospaceFont)
                .textual.lineSpacing(.fontScaled(0.39))
                .textual.fontScale(0.882)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, language.isEmpty ? 9 : 23)
                .padding(.bottom, 9)
                .padding(.leading, 14)
                .modifier(CodeBlockTrailingRoom(hasLanguage: !language.isEmpty))
        }
        .foregroundStyle(Color(palette.text))
        .background(Color(palette.background))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        // One point, or the vault theme's border width.
        .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(Color(palette.border), lineWidth: theme?.codeBlockBorderWidth.map { width in CGFloat(min(max(width, 1), 6)) } ?? 1))
        .modifier(CodeBlockCorner(language: language, code: { configuration.codeBlock.text }, quietText: Color(palette.quietText),
                                  background: Color(palette.background)))
        .textual.blockSpacing(.fontScaled(top: 0.88, bottom: 0))
    }
}

/// The sizes Live Preview gives headings (`HeadingTypography`), so a heading does not jump
/// when the note switches to reading.
struct ObsidianHeadingStyle: StructuredText.HeadingStyle {
    /// The vault's theme: heading sizes, weights, colors and fonts (`HeadingTypography`).
    var theme: NoteThemeStyle? = nil
    var typography = NoteTypography.standard
    var textSize: Double = 17

    func makeBody(configuration: Configuration) -> some View {
        let level = min(max(configuration.headingLevel, 1), 6)
        let index = level - 1
        let headingColor = theme?.headingColors[index]
        // The theme's heading font, unless `appearance.json` names a text font, which wins.
        let family = typography.usesAppearanceTextFont ? nil : theme?.headingFamilies[index]
        let ornament = theme?.headingOrnaments[index]
        // The family is set around the scale, which scales the font it finds.
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            // Text a theme puts before a heading (`::before`), such as a level marker.
            if let prefix = ornament?.prefix {
                Text(prefix)
                    .foregroundStyle(ornament?.prefixColor.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
            }
            configuration.label
        }
        .textCase(ornament?.isUppercase == true ? .uppercase : nil)
        .modifier(HeadingGrowthScale(level: level, theme: theme))
        .modifier(OptionalFontFamily(family: family, textSize: textSize))
        .fontWeight(Self.swiftUIWeight(HeadingTypography.weight(level: level, theme: theme)))
        .italic(theme?.headingItalic[index] == true)
        .foregroundStyle(headingColor.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(.primary))
        .modifier(HeadingOrnamentShapes(ornament: ornament, textSize: textSize))
        // Obsidian's reading view (`ReadingHeadingSpacing`), where a heading sits among other blocks in one text.
        .textual.blockSpacing(.fontScaled(top: ReadingHeadingSpacing.aboveInTextSizes, bottom: ReadingHeadingSpacing.belowInTextSizes))
    }

    static func swiftUIWeight(_ weight: PlatformFont.Weight) -> Font.Weight {
        switch weight {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        default: .semibold
        }
    }
}

/// A theme's heading background and underline, across the column as Obsidian draws them.
private struct HeadingOrnamentShapes: ViewModifier {
    let ornament: NoteThemeStyle.HeadingOrnament?
    let textSize: Double

    func body(content: Content) -> some View {
        if let ornament, ornament.background != nil || ornament.underlineColor != nil {
            content
                .padding(.horizontal, ornament.background == nil ? 0 : NoteThemeStyle.scaled(6, textSize: textSize))
                .padding(.bottom, ornament.underlineWidth.map { width in CGFloat(width) + NoteThemeStyle.scaled(3, textSize: textSize) } ?? 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ornament.background.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(Color.clear),
                            in: RoundedRectangle(cornerRadius: NoteThemeStyle.scaled(4, textSize: textSize)))
                .overlay(alignment: .bottom) {
                    if let underlineColor = ornament.underlineColor, let width = ornament.underlineWidth {
                        Rectangle().fill(Color(underlineColor)).frame(height: CGFloat(min(max(width, 0.5), 6))).accessibilityHidden(true)
                    }
                }
        } else {
            content
        }
    }
}

/// A heading in the theme's font family, at the note's text size before the heading's scale.
private struct OptionalFontFamily: ViewModifier {
    let family: ResolvedFontFamily?
    let textSize: Double

    func body(content: Content) -> some View {
        if let family {
            content.font(NoteTypography.swiftUIFont(family, size: textSize))
        } else {
            content
        }
    }
}

/// Tables as in Obsidian: a table wider than the note wraps its text and shrinks its images
/// until it fits, and scrolls sideways only when it cannot become that narrow.
struct ObsidianTableStyle: StructuredText.TableStyle {
    /// The vault's theme: table borders and header shading.
    var theme: NoteThemeStyle? = nil

    func makeBody(configuration: Configuration) -> some View {
        let borderStyle = theme?.tableBorderColor.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(.secondary.opacity(0.35))
        let headerStyle = theme?.tableHeaderBackground.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(.secondary.opacity(0.12))
        // Without a scroll view while the table fits the column: a scroll view around every
        // table cost layout and scrolling work, and took swipes meant for the note.
        Overflow(scrollsOnlyWhenWider: true) { overflowState in
            configuration.label
                .fixedSize(horizontal: false, vertical: true)
                .textual.tableCellSpacing(horizontal: 1, vertical: 1)
                .textual.tableBackground { layout in
                    FilledRectangles(rectangles: Self.headerShading(in: layout), style: headerStyle)
                    // A theme's stripes on every second row.
                    if let stripe = theme?.tableStripeBackground {
                        FilledRectangles(rectangles: Self.stripes(in: layout), style: Color(stripe))
                    }
                }
                .textual.tableOverlay { layout in
                    FilledRectangles(rectangles: Self.hairlines(in: layout), style: borderStyle)
                }
                // Live Preview's cell editor, aligned with the cells (none in reading view).
                .modifier(LivePreviewTableEditingOverlay())
                .padding(1)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(borderStyle, lineWidth: 1))
                .offeredScrollContainerWidth(overflowState.containerWidth)
        }
        .textual.blockSpacing(.init(top: 4, bottom: 12))
    }

    /// The header shading reaches the middle of the gap below it.
    private static func headerShading(in layout: StructuredText.TableLayout) -> [CGRect] {
        guard layout.numberOfRows > 0 else { return [] }
        var headerBounds = layout.rowBounds(0)
        if layout.numberOfRows > 1 { headerBounds.size.height = (headerBounds.maxY + layout.rowBounds(1).minY) / 2 - headerBounds.minY }
        return [headerBounds.integral]
    }

    /// The body's second, fourth, … rows, of those drawn.
    private static func stripes(in layout: StructuredText.TableLayout) -> [CGRect] {
        layout.drawnRowIndices.filter { row in row >= 2 && row.isMultiple(of: 2) }.map { row in layout.rowBounds(row).integral }
    }

    /// Gaps between cells include padding, so a hairline is drawn in their middle.
    private static func hairlines(in layout: StructuredText.TableLayout) -> [CGRect] {
        layout.horizontalDividers(below: layout.drawnRowIndices).map { divider in
            CGRect(x: divider.minX, y: divider.midY - 0.5, width: divider.width, height: 1)
        }
            + layout.verticalDividers().map { divider in CGRect(x: divider.midX - 0.5, y: divider.minY, width: 1, height: divider.height) }
    }
}

/// Rectangles of one color, each a view of its own. A `Canvas` over the whole table is drawn
/// into one texture, and a long table is taller than a texture can be: its lines and header
/// shading were then not drawn at all.
private struct FilledRectangles<Style: ShapeStyle>: View {
    let rectangles: [CGRect]
    let style: Style

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(rectangles.indices, id: \.self) { rectangleIndex in
                let rectangle = rectangles[rectangleIndex]
                Rectangle().fill(style)
                    .frame(width: rectangle.width, height: rectangle.height)
                    .offset(x: rectangle.minX, y: rectangle.minY)
            }
        }
    }
}

extension View {
    /// Offers the view the width of the scroll view around it; see `ScrollContainerWidthProposal`.
    fileprivate func offeredScrollContainerWidth(_ containerWidth: CGFloat?) -> some View {
        ScrollContainerWidthProposal(containerWidth: containerWidth) { self }
    }
}

/// Offers its content the width of the scroll view around it. A scroll view offers no width
/// along the way it scrolls, so a table inside one would never wrap. The content keeps the
/// width it answers with, which is wider than the scroll view when it cannot fit.
private struct ScrollContainerWidthProposal: Layout {
    /// Nil until the scroll view has been laid out; the content then takes the width it likes.
    let containerWidth: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(contentProposal(for: proposal)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: contentProposal(for: proposal))
    }

    private func contentProposal(for proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: containerWidth ?? proposal.width, height: proposal.height)
    }
}

struct ObsidianTableCellStyle: StructuredText.TableCellStyle {
    /// The vault's theme: the header's text color.
    var theme: NoteThemeStyle? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(configuration.row == 0 ? .semibold : .regular)
            .foregroundStyle(configuration.row == 0 ? (theme?.tableHeaderTextColor.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(.primary)) : AnyShapeStyle(.primary))
            .textual.padding(.fontScaled(top: 0.35, leading: 0.6, bottom: 0.35, trailing: 0.6))
            .modifier(EditedTableCellRoom(row: configuration.row, column: configuration.column))
    }
}

struct ObsidianBlockQuoteStyle: StructuredText.BlockQuoteStyle {
    /// The vault's theme: the bar's color and thickness, and the quote's text.
    var theme: NoteThemeStyle? = nil

    func makeBody(configuration: Configuration) -> some View {
        let barStyle = theme?.blockquoteBorderColor.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(.tint.opacity(0.7))
        let barWidth = theme?.blockquoteBorderThickness.map { thickness in CGFloat(min(max(thickness, 1), 8)) } ?? 3
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: barWidth / 2).fill(barStyle).frame(width: barWidth)
            configuration.label
                // The text's own color, as in Obsidian and Live Preview; the bar marks the quote.
                .foregroundStyle((theme?.blockquoteColor ?? theme?.textNormal).map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(.primary))
                .textual.padding(.horizontal, .fontScaled(0.9))
                .textual.padding(.vertical, .fontScaled(theme?.blockquoteBackground == nil ? 0 : 0.5))
        }
        // A theme's quote box spans the column, as in Obsidian, with its background and corners.
        .frame(maxWidth: theme?.blockquoteBackground == nil ? nil : .infinity, alignment: .leading)
        .background(theme?.blockquoteBackground.map { color in AnyShapeStyle(Color(color)) } ?? AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: CGFloat(min(theme?.blockquoteRadius ?? 0, 24))))
    }
}

/// A horizontal rule in the theme's color and thickness, or the system's divider.
struct ObsidianThematicBreakStyle: StructuredText.ThematicBreakStyle {
    var theme: NoteThemeStyle? = nil

    func makeBody(configuration: Configuration) -> some View {
        ThemedRule(theme: theme).textual.blockSpacing(.fontScaled(top: 1, bottom: 1))
    }
}

/// A dashed or dotted line across the column.
private struct DashedRule: View {
    let color: Color
    let thickness: CGFloat
    let isDotted: Bool

    var body: some View {
        GeometryReader { geometry in
            Path { path in
                path.move(to: CGPoint(x: 0, y: thickness / 2))
                path.addLine(to: CGPoint(x: geometry.size.width, y: thickness / 2))
            }
            .stroke(color, style: StrokeStyle(lineWidth: thickness, lineCap: isDotted ? .round : .butt, dash: isDotted ? [0.1, thickness * 3] : [thickness * 4, thickness * 3]))
        }
    }
}

/// The rule itself, shared by reading view and Live Preview.
struct ThemedRule: View {
    let theme: NoteThemeStyle?

    var body: some View {
        let thickness = CGFloat(min(max(theme?.horizontalRuleThickness ?? 1, 0.5), 6))
        if let style = theme?.horizontalRuleStyle {
            // Dashed or dotted, as the theme draws its rule.
            DashedRule(color: theme?.horizontalRuleColor.map { color in Color(color) } ?? Color(NoteThemeStyle.systemSeparator), thickness: thickness, isDotted: style == "dotted")
                .frame(height: thickness).accessibilityHidden(true)
        } else if let color = theme?.horizontalRuleColor {
            Rectangle().fill(Color(color)).frame(height: thickness)
                .accessibilityHidden(true)
        } else {
            Divider()
        }
    }
}

// MARK: Callouts

struct CalloutView<Body: View>: View {
    let type: String
    let title: String
    let folding: CalloutFolding
    let root: URL
    let textSize: Double
    let navigate: (String, Bool) -> Void
    /// Scrolls to a heading of the note that shows the callout; nil leaves `#Heading` links
    /// in the title to `navigate`.
    let scrollToHeading: ((String) -> Void)?
    @ViewBuilder let content: () -> Body
    @Environment(\.displayScale) private var displayScale
    @Environment(\.embeddedImageZoomScale) private var imageZoomScale
    @Environment(\.noteIcons) private var noteIcons
    @Environment(\.accent) private var accent
    @Environment(\.noteTypography) private var typography
    @Environment(\.noteTheme) private var theme
    @State private var localIsExpanded: Bool
    @Environment(\.calloutFoldNote) private var foldNote

    /// The person's expansion, kept for the note when it is known (`CalloutFoldStore`).
    private var isExpanded: Bool {
        get {
            guard let foldNote else { return localIsExpanded }
            return foldNote.store.isExpanded(notePath: foldNote.notePath, key: CalloutFoldKeys.calloutKey(type: type, title: foldKeyTitle,
                occurrence: foldOccurrence),
                                             initially: folding != .collapsed)
        }
        nonmutating set {
            localIsExpanded = newValue
            foldNote?.store.setExpanded(newValue, notePath: foldNote?.notePath ?? "", key: CalloutFoldKeys.calloutKey(type: type,
                title: foldKeyTitle, occurrence: foldOccurrence))
        }
    }
    /// The title as written in the note, which the fold key is made of.
    var foldKeyTitle: String
    /// Which of the callouts with this type and title it is: callouts alike have one key each.
    var foldOccurrence: Int

    /// Whether Markdown has a wikilink, a Markdown link or a web address, which a tap follows.
    static func containsLink(_ markdown: String) -> Bool {
        markdown.contains("[[") || markdown.contains("](") || markdown.contains("://")
    }
    /// Graphite's 8 points, or the theme's corner radius.
    private var calloutRadius: CGFloat {
        theme?.calloutRadius.map { radius in NoteThemeStyle.scaled(radius, textSize: textSize) } ?? GraphiteChrome.blockCornerRadius
    }

    init(type: String, title: String, folding: CalloutFolding, root: URL, textSize: Double, navigate: @escaping (String, Bool) -> Void,
         scrollToHeading: ((String) -> Void)? = nil,
         foldKeyTitle: String? = nil, foldOccurrence: Int = 0, @ViewBuilder content: @escaping () -> Body) {
        // A callout written for one device (`> [!iphone]-`) starts open on that device and folded on the others.
        let startingFolding = CalloutFolding.starting(type: type, written: folding, on: SettingsDevice.current.calloutDevice)
        self.type = type; self.title = title; self.folding = startingFolding; self.root = root; self.textSize = textSize; self.navigate = navigate
        self.scrollToHeading = scrollToHeading; self.content = content
        _localIsExpanded = State(initialValue: startingFolding != .collapsed)
        self.foldKeyTitle = foldKeyTitle ?? title
        self.foldOccurrence = foldOccurrence
    }

    private static var paddingPoints: CGFloat { 12 }

    var body: some View {
        let appearance = CalloutAppearance(type: type, theme: theme)
        let tint = appearance.color.opacity(theme?.calloutTintOpacity ?? CalloutAppearance.tintOpacity)
        Group {
            if folding == .notFoldable, title.isEmpty || CalloutIconTitle.emoji(in: title) != nil {
                // Notion's callout (`> [!tip] 💡`, `> [!info|no-title]`): its icon on the first line of the body and no title row,
                // in the type's tint. The parser leaves the title empty only for `no-title`, where the type's glyph stands for it.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    notionIcon(appearance).accessibilityLabel(Text(type.capitalized))
                    VStack(alignment: .leading, spacing: 8) { content().environment(\.tableGroundTint, tint) }
                        .textual.expectedWidthInset(by: 2 * Self.paddingPoints)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    titleRow(appearance)
                    // A table cell's editor paints the callout's tint under the text it covers.
                    if isExpanded { content().environment(\.tableGroundTint, tint).textual.expectedWidthInset(by: 2 * Self.paddingPoints) }
                }
            }
        }
        .padding(Self.paddingPoints)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint, in: RoundedRectangle(cornerRadius: calloutRadius))
        .overlay {
            // A theme's callout border, in the callout's own color.
            if let borderWidth = theme?.calloutBorderWidth {
                RoundedRectangle(cornerRadius: calloutRadius).strokeBorder(appearance.color, lineWidth: CGFloat(min(max(borderWidth, 0.5), 6)))
            }
        }
        // The title decides the side of the whole callout, as in Obsidian.
        .startingFromTheSide(ofFirstLetterIn: title)
    }

    /// The emoji of the title, or the type's glyph in its title colour when the title is hidden (`no-title`), each as wide
    /// as the emoji's size, so the text of every such callout starts at the same place.
    private func notionIcon(_ appearance: CalloutAppearance) -> some View {
        let iconSize = textSize * CalloutAppearance.notionIconScale
        return Group {
            if let emoji = CalloutIconTitle.emoji(in: title) {
                Text(emoji).font(typography.textSwiftUIFont(size: iconSize))
            } else {
                Image(systemName: appearance.systemImage).font(typography.textSwiftUIFont(size: textSize * 1.1)).foregroundStyle(appearance.titleColor)
            }
        }
        .frame(width: iconSize)
    }

    /// The type's icon, the title and the fold chevron, which fold the callout.
    private func titleRow(_ appearance: CalloutAppearance) -> some View {
        Button {
            if folding != .notFoldable { withAnimation(GraphiteMotion.animation(for: .control)) { isExpanded.toggle() } }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: appearance.systemImage).foregroundStyle(appearance.titleColor)
                // A link in the title takes the tap before the fold button does. Textual
                // covers the whole text with its link tap, which took every tap on the
                // title, so a folded callout opened only from its icon or chevron: a
                // title without a link leaves the tap to the fold button.
                StructuredText(title, parser: ObsidianMarkdownParser(baseURL: root, textSize: textSize))
                    .id(textSize)
                    .font(typography.textSwiftUIFont(size: textSize).weight(.semibold))
                    .foregroundStyle(appearance.titleColor)
                    .textual.inlineStyle(InlineStyle.default.link(.foregroundColor(accent)))
                    .textual.imageAttachmentLoader(VaultImageLoader(root: root, displayScale: displayScale, zoomScale: imageZoomScale,
                                                                    iconPictures: noteIcons?.pictures))
                    .textual.attachmentScale(imageZoomScale)
                    .environment(\.openURL, ObsidianMarkdownText.linkAction(root: root, navigate: navigate, scrollToHeading: scrollToHeading))
                    .allowsHitTesting(Self.containsLink(title))
                if folding != .notFoldable {
                    FoldChevron(isOpen: isExpanded).font(.caption.weight(.semibold)).foregroundStyle(appearance.titleColor)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A callout that does not fold read as a button that did nothing; its title is the heading of what follows.
        .accessibilityRemoveTraits(folding == .notFoldable ? .isButton : [])
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint(folding == .notFoldable ? "" : (isExpanded ? "Collapses the callout" : "Expands the callout"))
    }
}

/// Obsidian's callout types, their aliases, colors, and icons.
struct CalloutAppearance {
    /// The opacity of the callout's color behind it.
    static let tintOpacity = 0.1
    /// The size of a Notion callout's emoji beside its text (`CalloutIconTitle`), as Notion draws it: about 22 pixels at 16.
    static let notionIconScale = 1.35
    /// The color the callout is tinted with.
    var color: Color
    /// The title, its icon and its fold chevron: the same color, darkened in light
    /// appearance until it reads on the tint (the system colors alone read about 2:1 there).
    var titleColor: Color
    let systemImage: String

    init(type: String) {
        let systemColor: PlatformColor
        switch type {
        case "abstract", "summary", "tldr": (systemColor, systemImage) = (.systemCyan, "list.clipboard")
        case "info": (systemColor, systemImage) = (.systemBlue, "info.circle")
        case "todo": (systemColor, systemImage) = (.systemBlue, "checkmark.circle")
        case "tip", "hint", "important": (systemColor, systemImage) = (.systemTeal, "flame")
        case "success", "check", "done": (systemColor, systemImage) = (.systemGreen, "checkmark")
        case "question", "help", "faq": (systemColor, systemImage) = (.systemOrange, "questionmark.circle")
        case "warning", "caution", "attention": (systemColor, systemImage) = (.systemOrange, "exclamationmark.triangle")
        case "failure", "fail", "missing": (systemColor, systemImage) = (.systemRed, "xmark")
        case "danger", "error": (systemColor, systemImage) = (.systemRed, "bolt")
        case "bug": (systemColor, systemImage) = (.systemRed, "ladybug")
        case "example": (systemColor, systemImage) = (.systemPurple, "list.bullet")
        case "quote", "cite": (systemColor, systemImage) = (.systemGray, "quote.opening")
        // The steps for one device (`DeviceCallouts`).
        case "iphone": (systemColor, systemImage) = (.systemGray, "iphone")
        case "ipad": (systemColor, systemImage) = (.systemGray, "ipad")
        case "mac": (systemColor, systemImage) = (.systemGray, "laptopcomputer")
        default: (systemColor, systemImage) = (.systemBlue, "pencil")
        }
        color = Color(systemColor)
        titleColor = Color(PlatformColor.legibleOnOwnTint(systemColor, tintOpacity: Self.tintOpacity))
    }

    /// The type's colors from the vault's theme when it sets them (an unknown type takes the
    /// note color, as in Obsidian), its title kept readable on the tint; else Graphite's.
    init(type: String, theme: NoteThemeStyle?) {
        self.init(type: type)
        let lowercasedType = type.lowercased()
        guard let themed = theme?.calloutColors[lowercasedType] ?? theme?.calloutColors[ObsidianCalloutTypes.canonicalType(lowercasedType)] else { return }
        color = Color(themed.tint)
        titleColor = Color(themed.title)
    }
}

// MARK: Attachments and media

/// Draws a vault image inside text, or an audio file's player (`InlineAudioAttachment`). One given a width (`![[photo.jpg|250]]`) is decoded for that
/// width at the screen's scale, not for the inline limit: a row of ten 250-point camera photos
/// held ten 1,800-pixel pictures, about 10 MB each, where 750 pixels show them as sharply.
struct VaultImageLoader: AttachmentLoader {
    let root: URL
    /// Pixels a point where the text is shown; a scale below 1 is a view not on a screen yet.
    let displayScale: CGFloat
    /// How much the note is zoomed, which a picture given a width is drawn and decoded larger by.
    var zoomScale: Double = 1
    /// The window's pictures of notes' icons, which icons before links are drawn from; nil while icons are off.
    let iconPictures: NoteIconPictures?

    /// The pixels of an icon drawn before a link (`NoteIconInlineAddress`).
    private func iconImage(_ named: NoteIconInlineAddress.Named) async throws -> CGImage {
        let side = NoteIconPictures.pixelDimension
        switch named {
        case .symbol(let systemName):
            return try NoteIconSymbolPicture.image(systemName: systemName, pixelDimension: side)
        case .emoji(let emoji):
            return try NoteIconSquarePicture.emoji(emoji, pixelDimension: side)
        case .vaultFile(let fileLocation):
            return try NoteIconSquarePicture.squared(try await ReadingImageCache.shared.thumbnail(for: fileLocation, kind: .inline,
                                                                                                   displayPixelWidth: side).image, pixelDimension: side)
        case .webAddress(let address):
            guard let iconPictures else { throw NoteIconPictureError.iconsOff }
            return try NoteIconSquarePicture.squared(try await iconPictures.picture(at: .webAddress(address)).image, pixelDimension: side)
        }
    }

    func attachment(for location: URL, text: String, environment: ColorEnvironmentValues) async throws -> AnyAttachment {
        if let named = NoteIconInlineAddress.named(by: location) {
            let displaySize = PreviewImageFragment.displaySize(in: location)
            return AnyAttachment(VaultImageAttachment(image: try await iconImage(named), description: text, displaySize: displaySize, path: nil,
                                                      iconSide: displaySize.map { size in Double(size.width) }) as any Textual.Attachment)
        }
        let fileLocation = URL(fileURLWithPath: location.path)
        guard location.isFileURL, isInsideVault(fileLocation) else {
            throw GraphiteError.outsideVault
        }
        if InlineAudioAttachment.isAudio(fileLocation) {
            return AnyAttachment(InlineAudioAttachment(location: fileLocation, name: text) as any Textual.Attachment)
        }
        let thumbnail = try await ReadingImageCache.shared.thumbnail(for: fileLocation, kind: .inline, displayPixelWidth: displayPixelWidth(for: location))
        return AnyAttachment(VaultImageAttachment(image: thumbnail.image, description: text, displaySize: PreviewImageFragment.displaySize(in: location),
                                                  path: vaultPath(of: fileLocation), statedWidth: thumbnail.statedWidth,
                                                  isDrawing: thumbnail.isEditableDrawing) as any Textual.Attachment)
    }

    private func isInsideVault(_ fileLocation: URL) -> Bool {
        fileLocation.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/")
    }

    /// The widest the image is shown, in pixels, when the embed gives it a width; nil otherwise,
    /// as an image without one is laid out at its pixel size, or at the width its file states.
    func displayPixelWidth(for location: URL) -> Int? {
        guard let displaySize = PreviewImageFragment.displaySize(in: location) else { return nil }
        return EmbeddedImageDisplayWidth.pixelWidth(columnWidth: nil, displaySize: displaySize.scaled(by: zoomScale), displayScale: displayScale)
    }

    /// The picture's path in the vault, which its zoom names.
    private func vaultPath(of fileLocation: URL) -> VaultPath? {
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        let picturePath = fileLocation.standardizedFileURL.resolvingSymlinksInPath().path
        guard picturePath.hasPrefix(rootPath) else { return nil }
        return try? VaultPath(String(picturePath.dropFirst(rootPath.count))) // Not a vault path: the picture has no zoom.
    }

    /// The image the cache made last, drawn at once while `attachment(for:text:environment:)`
    /// checks it is current; a note exported to PDF loads its images into the cache first, for
    /// no width, which is used when none was made for the image's width.
    /// An audio file's player needs nothing loaded, so it is always at hand.
    func readyAttachment(for location: URL, text: String, environment: ColorEnvironmentValues) -> AnyAttachment? {
        let fileLocation = URL(fileURLWithPath: location.path)
        guard location.isFileURL else { return nil }
        if InlineAudioAttachment.isAudio(fileLocation), isInsideVault(fileLocation) {
            return AnyAttachment(InlineAudioAttachment(location: fileLocation, name: text) as any Textual.Attachment)
        }
        guard let thumbnail = ReadingImageCache.shared.lastThumbnail(for: fileLocation, kind: .inline, displayPixelWidth: displayPixelWidth(for: location))
                ?? ReadingImageCache.shared.lastThumbnail(for: fileLocation, kind: .inline) else { return pictureRoom(for: location, text: text) }
        return AnyAttachment(VaultImageAttachment(image: thumbnail.image, description: text, displaySize: PreviewImageFragment.displaySize(in: location),
                                                  path: vaultPath(of: fileLocation), statedWidth: thumbnail.statedWidth,
                                                  isDrawing: thumbnail.isEditableDrawing) as any Textual.Attachment)
    }
}

extension VaultImageLoader {
    /// What stands for a picture not decoded yet; nil while its shape is not known.
    private func pictureRoom(for location: URL, text: String) -> AnyAttachment? {
        let fileLocation = URL(fileURLWithPath: location.path), displaySize = PreviewImageFragment.displaySize(in: location)
        guard let aspectRatio = ReadingPictureShapes.shared.aspectRatio(of: fileLocation),
              let unsizedWidth = displaySize.map({ size in Double(size.width) }) ?? ReadingPictureShapes.shared.inlinePixelWidth(of: fileLocation)
        else { return nil }
        return AnyAttachment(VaultPictureRoom(aspectRatio: aspectRatio, unsizedWidth: unsizedWidth, displaySize: displaySize,
                                              description: text) as any Textual.Attachment)
    }
}

/// The room of a picture inside a line, of the width the note gives it (`![[photo.jpg|250]]`) or else its own, until it is
/// decoded. The line was a word high until then, and the text around it moved as its pictures came.
struct VaultPictureRoom: Attachment {
    let aspectRatio: CGFloat
    /// How wide it is where the note gives no width.
    let unsizedWidth: Double
    let displaySize: EmbedDisplaySize?
    let description: String

    @MainActor var body: some View {
        Rectangle().fill(.quaternary.opacity(0.4)).appearsAfterDelay()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, in environment: TextEnvironmentValues) -> CGSize {
        VaultImageAttachment.size(unsizedWidth: unsizedWidth, aspectRatio: aspectRatio, displaySize: displaySize, proposal: proposal, in: environment)
    }
}

struct VaultImageAttachment: Attachment {
    /// Pixels decoded when the image was loaded, off the main thread, so drawing the text
    /// does not decode the image again.
    let image: CGImage
    let description: String
    /// Obsidian's `|width` or `|widthxheight` sizing.
    let displaySize: EmbedDisplaySize?
    /// The picture's path in the vault; nil outside it.
    let path: VaultPath?
    /// For an icon before a link, the side of its square, in points (`NoteIconInlineAddress`).
    var iconSide: Double? = nil
    /// How wide a drawing says it is, in points (`ReadingThumbnail.statedWidth`).
    var statedWidth: CGFloat? = nil
    /// Whether it is a Graphite drawing with see-through parts, shown on white in the dark (`PicturePage`).
    var isDrawing = false
    @MainActor var body: some View {
        InlinePictureView(image: image, description: description, path: path, isDrawing: isDrawing)
    }
    func baselineOffset(in environment: TextEnvironmentValues) -> CGFloat {
        iconSide.map { side in -side * Self.zoomScale(in: environment) * NoteIconInlineAddress.shareBelowBaseline } ?? 0
    }
    func sizeThatFits(_ proposal: ProposedViewSize, in environment: TextEnvironmentValues) -> CGSize {
        let zoomScale = Self.zoomScale(in: environment)
        if let iconSide { return CGSize(width: iconSide * zoomScale, height: iconSide * zoomScale) }
        let width = Double(image.width), height = Double(image.height)
        guard width > 0, height > 0 else { return CGSize(width: 300, height: 200) }
        return Self.size(unsizedWidth: min(width, statedWidth.map { points in Double(points) } ?? width), aspectRatio: width / height,
                         displaySize: displaySize, proposal: proposal, in: environment)
    }
    /// The size of a picture inside a line: as wide as the note gives, or else `unsizedWidth`, narrower where less is offered.
    static func size(unsizedWidth: Double, aspectRatio: Double, displaySize: EmbedDisplaySize?, proposal: ProposedViewSize,
                     in environment: TextEnvironmentValues) -> CGSize {
        let naturalWidth = (displaySize?.fittedWidth(aspectRatio: aspectRatio) ?? unsizedWidth) * zoomScale(in: environment)
        let fittedWidth = min(max(proposal.width ?? naturalWidth, narrowestFittedWidth), naturalWidth)
        return CGSize(width: fittedWidth, height: fittedWidth / aspectRatio)
    }
    /// How much the note's text is zoomed (HUNT-388): the scale reaches the text's layout, which is not built again for it.
    /// A picture's width and an icon's square, both given at the default text size, grow by it.
    private static func zoomScale(in environment: TextEnvironmentValues) -> Double {
        environment.attachmentScale.isFinite && environment.attachmentScale > 0 ? environment.attachmentScale : 1
    }
    /// The narrowest, in points, an image is drawn where it is offered less, as in a table
    /// too crowded to fit the note: narrower, a figure can no longer be made out.
    private static let narrowestFittedWidth: Double = 48
    /// Encoded only when the text is copied or exported: showing the image never needs it.
    func pngData() -> Data? { try? ImageEncoding.pngData(from: image) }
}

/// `![[recording.mp3]]` inside text, as in a table cell, drawn as Obsidian draws it: a
/// player in the line rather than a link to the file. An embed on a line of its own is a
/// block (`RenderedBlock.audio`) instead.
struct InlineAudioAttachment: Attachment {
    let location: URL
    /// The file's name, which the player gives as its help and accessibility label.
    let name: String

    /// Whether the text's attachment at this URL is an audio file, which is played rather
    /// than drawn as a picture.
    static func isAudio(_ location: URL) -> Bool {
        location.isFileURL && DocumentKind.audioFileExtensions.contains(location.pathExtension.lowercased())
    }

    /// The Markdown that draws the audio file at `location` as a player inside text, or nil
    /// when the file is not audio.
    static func markdown(name: String, location: URL) -> String? {
        guard isAudio(location) else { return nil }
        return "![\(ReadingViewBuilder.escapedLabel(name))](\(GraphiteOpenLink.markdownDestination(location)))"
    }

    var description: String { name }

    /// Its play button and position bar take the clicks and taps, not the text's links.
    var takesItsOwnTouches: Bool { true }

    @MainActor var body: some View {
        EmbeddedAudioPlayer(location: location, name: name, layout: .inline)
            // Text selection's overlay covers the text and would take the player's clicks.
            .textual.excludedFromTextInteraction()
            // A Live Preview table's tap target covers its cells and leaves the player's
            // clicks to the player.
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: TableCellControlFrame.Key.self,
                                           value: [geometry.frame(in: .named(LivePreviewTableEditor.blockCoordinateSpaceName))])
                }
            }
    }

    /// As wide as Obsidian's player, narrower where the column offers less, down to a width
    /// that still holds the button, a bar and the times.
    func sizeThatFits(_ proposal: ProposedViewSize, in environment: TextEnvironmentValues) -> CGSize {
        let width = min(max(proposal.width ?? Self.naturalWidth, Self.narrowestWidth), Self.naturalWidth)
        return CGSize(width: width, height: Self.height)
    }

    static let naturalWidth: CGFloat = 300
    static let narrowestWidth: CGFloat = 170
    /// The row's fixed height: a touch target on iOS and iPadOS, a small control on the Mac.
    #if os(macOS)
    static let height: CGFloat = 28
    #else
    static let height: CGFloat = 40
    #endif
}

/// What reading view and Live Preview show an image or drawing file with.
struct ReadingThumbnail: @unchecked Sendable {
    // Sendable by hand only for `image`: a CGImage is immutable once made.
    /// Pixels decoded off the main thread when the file was read, no larger than the place
    /// the image is shown needs, so drawing it decodes nothing.
    let image: CGImage
    /// Width over height, 1 when the image has no size.
    let aspectRatio: CGFloat
    /// Whether the file is a Graphite drawing that can be edited. An image inside text or in the grid, which only a white
    /// page behind it asks this for (`PicturePage`), is checked only when it has see-through parts, and false otherwise.
    let isEditableDrawing: Bool
    /// How wide, in points, an SVG or PDF inside text says it is; nil for a photo, which is as wide as its pixels, and
    /// where the note or the column gives the width.
    var statedWidth: CGFloat? = nil
}

enum ReadingThumbnailKind: String {
    /// An image or drawing on a line of its own, which can be opened for editing.
    case block
    /// An image inside text, drawn by the text renderer.
    case inline
    /// A square of the phone's grid of pictures, which shows only the middle of a long one.
    case tile

    /// The longest side in pixels, whatever the width the image is shown at. An inline
    /// image is laid out at its pixel size, so its limit also sets how large it appears.
    var maximumDimension: Int {
        switch self {
        case .block: 2400
        case .inline: 1800
        case .tile: 1200
        }
    }

    /// The pixels a point an SVG or PDF inside text is drawn with: sharp on every screen, also in a zoomed note.
    static let pixelsPerPointOfStatedWidth: CGFloat = 4
}

extension EnvironmentValues {
    /// The widest, in points, a note's column shows an image on a line of its own; nil when
    /// the column is as wide as the window.
    @Entry var embeddedImageColumnWidth: CGFloat? = nil
    /// The highest, in points, an image on a line of its own is shown; nil where the page scrolls, so its height is no limit.
    @Entry var embeddedImageMaximumHeight: CGFloat? = nil
    /// How much the note's text is zoomed (`NoteFontSize.zoomScale`), which the widths
    /// its pictures are given (`|300`) are multiplied by.
    @Entry var embeddedImageZoomScale: Double = 1
}

/// The width an image on a line of its own is shown at and decoded for.
enum EmbeddedImageDisplayWidth {
    /// The width, in points, the note gives the image, or the narrower one at which it is as high as it may be; nil for the
    /// column's width.
    static func width(ofAspectRatio aspectRatio: CGFloat, displaySize: EmbedDisplaySize?, maximumHeight: CGFloat?) -> CGFloat? {
        [displaySize.map { size in CGFloat(size.fittedWidth(aspectRatio: aspectRatio)) }, maximumHeight.map { height in height * aspectRatio }]
            .compactMap { width in width }.min()
    }

    /// The widest the image is shown, in pixels: the note's column, or the narrower width
    /// Obsidian's `|400` gives it. Nil when neither bounds it, and only the kind's longest
    /// side then does.
    static func pixelWidth(columnWidth: CGFloat?, displaySize: EmbedDisplaySize?, displayScale: CGFloat) -> Int? {
        let boundingWidths = [columnWidth, displaySize.map { size in CGFloat(size.width) }].compactMap { width in width }
        guard let narrowestWidth = boundingWidths.min(), narrowestWidth.isFinite, narrowestWidth > 0 else { return nil }
        // A scale below 1 is a view not yet on a screen; it is decoded again once it is.
        let pixelWidth = (narrowestWidth * max(displayScale, 1)).rounded(.up)
        // Past the kind's longest side the width no longer changes what is decoded.
        return Int(min(pixelWidth, CGFloat(ReadingThumbnailKind.block.maximumDimension)))
    }
}

/// Thumbnails already made, so an image scrolled back into view, or a note shown again, is
/// not read and scaled again. An entry is used only while its file has the modification
/// date and size it was made from: saving a drawing makes that drawing again and leaves the
/// note's other images cached.
final class ReadingImageCache: @unchecked Sendable {
    // Sendable by hand: NSCache is thread-safe, the decodes under way guard themselves, and the class has no other mutable state.
    static let shared = ReadingImageCache()

    /// A small share of the device's memory, counted in decoded bytes. NSCache
    /// also empties itself when the system runs short of memory.
    static let defaultTotalCostLimit = Int(min(ProcessInfo.processInfo.physicalMemory / 32, 128 * 1024 * 1024))

    private final class Entry {
        let fileModificationDate: Date
        let fileByteCount: Int
        let thumbnail: ReadingThumbnail

        init(fileModificationDate: Date, fileByteCount: Int, thumbnail: ReadingThumbnail) {
            self.fileModificationDate = fileModificationDate; self.fileByteCount = fileByteCount; self.thumbnail = thumbnail
        }
    }

    private let entries = NSCache<NSString, Entry>()
    /// The key of the thumbnail last made or handed out for each file and kind, whatever its
    /// width, so `latestThumbnail(for:kind:)` finds it without knowing that width.
    private let latestKeys = NSCache<NSString, NSString>()
    private let decodesUnderWay = PictureDecodesUnderWay()

    /// Reads a picture for `browsedThumbnail` without downloading it; nil for one only in the cloud that has no thumbnail.
    typealias BrowsedImageReader = @Sendable (_ location: URL, _ pixelWidth: Int) async throws -> CGImage?
    private let readBrowsedImage: BrowsedImageReader

    /// - Parameter readBrowsedImage: How a picture is read without a download, which a test stands in for.
    init(totalCostLimit: Int = ReadingImageCache.defaultTotalCostLimit, readBrowsedImage: @escaping BrowsedImageReader = { location, pixelWidth in
        let limit = PreviewPixelLimit(maximumPixelDimension: ReadingThumbnailKind.inline.maximumDimension, displayPixelWidth: pixelWidth)
        return try await ImageFileService().imageWithoutDownload(at: location, limit: limit, maximumCloudPixelDimension: pixelWidth)
    }) {
        self.readBrowsedImage = readBrowsedImage
        entries.totalCostLimit = totalCostLimit
    }

    /// The thumbnail last made by `browsedThumbnail`, or for the note's own text at the same width.
    func lastBrowsedThumbnail(for location: URL, pixelWidth: Int) -> ReadingThumbnail? {
        entries.object(forKey: Self.browsedKey(for: location, pixelWidth: pixelWidth))?.thumbnail
            ?? lastThumbnail(for: location, kind: .inline, displayPixelWidth: pixelWidth)
    }

    /// The picture for a list or a grid being looked through, `pixelWidth` pixels wide. A picture only in the cloud shows
    /// its provider's thumbnail, and none where there is none: looking through pictures downloads nothing. Kept under a key
    /// of its own, so that a note never shows the provider's smaller picture for its embed.
    func browsedThumbnail(for location: URL, pixelWidth: Int) async throws -> ReadingThumbnail? {
        let key = Self.browsedKey(for: location, pixelWidth: pixelWidth)
        let attributes = try? FileManager.default.attributesOfItem(atPath: location.path) // Unread: the picture is not kept.
        let modificationDate = attributes?[.modificationDate] as? Date
        let byteCount = (attributes?[.size] as? NSNumber)?.intValue
        if let modificationDate, let byteCount, let entry = entries.object(forKey: key),
           entry.fileModificationDate == modificationDate, entry.fileByteCount == byteCount { return entry.thumbnail }
        guard let image = try await readBrowsedImage(location, pixelWidth) else { return nil }
        let thumbnail = ReadingThumbnail(image: image, aspectRatio: image.height > 0 ? CGFloat(image.width) / CGFloat(image.height) : 1,
                                         isEditableDrawing: false, statedWidth: nil)
        if let modificationDate, let byteCount {
            entries.setObject(Entry(fileModificationDate: modificationDate, fileByteCount: byteCount, thumbnail: thumbnail), forKey: key,
                              cost: image.bytesPerRow * image.height)
        }
        return thumbnail
    }

    private static func browsedKey(for location: URL, pixelWidth: Int) -> NSString {
        "browsed|\(pixelWidth)|\(location.standardizedFileURL.path)" as NSString
    }

    /// The thumbnail last made or handed out for the file, at whatever width it was decoded
    /// for, which may be older than the file. Live Preview draws the pictures of an image line
    /// among the line's text with it while the cursor shows one embed's source, the pictures
    /// its view decoded a moment before.
    func latestThumbnail(for location: URL, kind: ReadingThumbnailKind) -> ReadingThumbnail? {
        guard let key = latestKeys.object(forKey: Self.fileKey(for: location, kind: kind)) else { return nil }
        return entries.object(forKey: key)?.thumbnail
    }

    /// The thumbnail last made for the file, which may be older than the file; shown while
    /// `thumbnail(for:kind:displayPixelWidth:)` checks it, so a row scrolled back into view
    /// does not show a progress indicator first.
    func lastThumbnail(for location: URL, kind: ReadingThumbnailKind, displayPixelWidth: Int? = nil) -> ReadingThumbnail? {
        entries.object(forKey: Self.key(for: location, kind: kind, displayPixelWidth: displayPixelWidth))?.thumbnail
    }

    /// The file's thumbnail, decoded off the main thread unless the cached one is current.
    /// - Parameter displayPixelWidth: The widest the image is shown, in pixels, which it is
    ///   decoded for; nil to bound only its longest side.
    func thumbnail(for location: URL, kind: ReadingThumbnailKind, displayPixelWidth: Int? = nil) async throws -> ReadingThumbnail {
        let key = Self.key(for: location, kind: kind, displayPixelWidth: displayPixelWidth)
        let attributes = try? FileManager.default.attributesOfItem(atPath: location.path)
        let modificationDate = attributes?[.modificationDate] as? Date
        let byteCount = (attributes?[.size] as? NSNumber)?.intValue
        if let modificationDate, let byteCount, let entry = entries.object(forKey: key),
           entry.fileModificationDate == modificationDate, entry.fileByteCount == byteCount {
            latestKeys.setObject(key, forKey: Self.fileKey(for: location, kind: kind))
            return entry.thumbnail
        }
        // By its version as well: a picture saved again meanwhile is another picture.
        return try await decodesUnderWay.thumbnail(for: "\(key)|\(modificationDate?.timeIntervalSinceReferenceDate ?? 0)|\(byteCount ?? 0)") {
            try await self.decodeThumbnail(for: location, kind: kind, displayPixelWidth: displayPixelWidth, modificationDate: modificationDate, byteCount: byteCount)
        }
    }

    /// Decodes the file's thumbnail and keeps it under the version of the file it was asked for.
    private func decodeThumbnail(for location: URL, kind: ReadingThumbnailKind, displayPixelWidth: Int?, modificationDate: Date?,
                                 byteCount: Int?) async throws -> ReadingThumbnail {
        let key = Self.key(for: location, kind: kind, displayPixelWidth: displayPixelWidth)
        // Before the decode takes one of the app's two decoding slots, which a download would hold to its end.
        try await EmbeddedMediaDownload.makeLocalUnlessCancelled(location)
        let statedWidth = kind == .inline && displayPixelWidth == nil ? await ImageFileService().statedWidth(ofVectorPictureAt: location) : nil
        let pixelWidthOfStatedWidth = statedWidth.map { points in
            Int(min(points * ReadingThumbnailKind.pixelsPerPointOfStatedWidth, CGFloat(kind.maximumDimension)).rounded(.up))
        }
        // No place in a note is wider than the kind's longest side, so a panorama gets no more pixels than that; only a tall
        // picture has a longer side (`PreviewPixelLimit`).
        let limit = PreviewPixelLimit(maximumPixelDimension: kind.maximumDimension,
                                      displayPixelWidth: displayPixelWidth ?? pixelWidthOfStatedWidth ?? kind.maximumDimension)
        let image = try await ImageFileService().displayImage(at: location, limit: limit)
        let thumbnail = ReadingThumbnail(image: image, aspectRatio: image.height > 0 ? CGFloat(image.width) / CGFloat(image.height) : 1,
                                         isEditableDrawing: (kind == .block || image.maySeeThrough) && DrawingMetadataReader.hasEditableStrokes(at: location),
                                         statedWidth: statedWidth)
        if let modificationDate, let byteCount {
            entries.setObject(Entry(fileModificationDate: modificationDate, fileByteCount: byteCount, thumbnail: thumbnail), forKey: key,
                              cost: image.bytesPerRow * image.height)
            latestKeys.setObject(key, forKey: Self.fileKey(for: location, kind: kind))
        }
        return thumbnail
    }

    private static func key(for location: URL, kind: ReadingThumbnailKind, displayPixelWidth: Int?) -> NSString {
        "\(kind.rawValue)|\(displayPixelWidth.map(String.init) ?? "")|\(location.standardizedFileURL.path)" as NSString
    }

    private static func fileKey(for location: URL, kind: ReadingThumbnailKind) -> NSString {
        "\(kind.rawValue)|\(location.standardizedFileURL.path)" as NSString
    }
}

/// The player of an audio or video embed. It stops when released, so a player no view
/// keeps does not play on unseen.
final class EmbeddedMediaPlayback {
    let location: URL
    let player: AVPlayer
    /// The video was downloaded to play it while the device offloads videos when their note closes: it is offloaded once
    /// the player is let go (`VideoDownloads.offloadsWhenReleased`), unless another window plays it.
    var offloadsWhenReleased = false
    /// Called once the player is let go with the file and whether to offload it; the device's offload delay counts from
    /// then (`VideoDownloads.register`).
    var whenReleased: ((URL, _ offloads: Bool) -> Void)?
    /// The Mac's full-screen window of this video while it shows (`VideoFullScreen`).
    var fullScreenWindow: AnyObject?
    /// Pauses the player as another embedded one starts (`EmbeddedAVPlayer`).
    private var anotherPlayerStarting: NSObjectProtocol?

    init(location: URL) {
        self.location = location
        let embeddedPlayer = EmbeddedAVPlayer(url: location)
        player = embeddedPlayer
        player.isMuted = AudioOutputRoute.thisProcess == .silent
        anotherPlayerStarting = embeddedPlayer.pauseWhenAnotherStarts()
    }

    /// Whether this plays the file at `fileLocation`, whichever form of its URL reached it.
    func plays(_ fileLocation: URL) -> Bool {
        location == fileLocation || Self.file(of: location) == Self.file(of: fileLocation)
    }

    /// One URL for every form of a file's URL: the picture viewer reaches a video through the vault's folder with its
    /// links followed (`VaultPath.url(in:)`), the note's embeds through the vault's folder as opened, which on a device
    /// may be `/private/var/…` for `/var/…`. The folder is resolved, as it exists while the video is only in the cloud.
    static func file(of location: URL) -> URL {
        let standardized = location.standardizedFileURL
        return standardized.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(standardized.lastPathComponent)
    }

    deinit {
        if let anotherPlayerStarting { NotificationCenter.default.removeObserver(anotherPlayerStarting) }
        player.pause()
        whenReleased?(location, offloadsWhenReleased)
    }
}

/// The players of one note's reading view and Live Preview. The reading view's blocks are rows of a lazy stack, which
/// stops showing a row scrolled out of view and may discard it, and Live Preview's embeds are views made again as the
/// note switches view; keeping the players here lets a recording or a video play on while the user reads further down
/// the note or switches between the two. Observed, so an embed shows a player the picture viewer made for its video.
@Observable
final class ReadingMediaPlayers {
    /// Keyed by `EmbeddedMediaPlayback.file(of:)`: the picture viewer and the note's embeds reach one file by different
    /// forms of its URL.
    private var playbacks: [URL: EmbeddedMediaPlayback] = [:]

    func existingPlayback(for location: URL) -> EmbeddedMediaPlayback? { playbacks[EmbeddedMediaPlayback.file(of: location)] }

    func playback(for location: URL) -> EmbeddedMediaPlayback {
        let file = EmbeddedMediaPlayback.file(of: location)
        if let playback = playbacks[file] { return playback }
        let playback = EmbeddedMediaPlayback(location: location)
        playbacks[file] = playback
        return playback
    }

    /// Keeps a player that started playing, unless the note keeps one for its file already.
    func keep(_ playback: EmbeddedMediaPlayback) {
        let file = EmbeddedMediaPlayback.file(of: playback.location)
        if playbacks[file] == nil { playbacks[file] = playback }
    }

    /// Whether this is the player the note keeps for its file.
    func isKept(_ playback: EmbeddedMediaPlayback) -> Bool {
        playbacks[EmbeddedMediaPlayback.file(of: playback.location)] === playback
    }

    /// Releases, and so stops, the player of the file, as before it is offloaded.
    func release(_ location: URL) {
        playbacks[EmbeddedMediaPlayback.file(of: location)] = nil
    }

    /// Pauses every player, keeping where each was, as the note goes to source mode or off screen.
    func pauseAll() {
        for playback in playbacks.values { playback.player.pause() }
    }

    /// Releases, and so stops, the players of embeds the note no longer has.
    func keepPlaybacks(for locations: Set<URL>) {
        let keptFiles = Set(locations.map(EmbeddedMediaPlayback.file(of:)))
        guard !playbacks.keys.allSatisfy(keptFiles.contains) else { return } // Unchanged: the embeds are not told.
        playbacks = playbacks.filter { file, _ in keptFiles.contains(file) }
    }
}

extension EnvironmentValues {
    @Entry var readingMediaPlayers: ReadingMediaPlayers? = nil
}

/// What Textual's selectable text does with the pictures it draws, each of which links to its
/// zoom: kept here, with the reading view's other uses of Textual (`check-imports`).
extension ReadingImageActions {
    /// What the links of a text do for its pictures, each of which links to its zoom
    /// (`GraphiteOpenLink.zoomedImageLink(path:)`): their menu, and ⌘-click to a new tab.
    /// Other links keep the text's own menu and are followed as they are.
    /// - Parameter offersMenu: False where the view around the text has its own menu that
    ///   offers the commands, as a rendered block in Live Preview on the iPad does.
    @MainActor func textLinkInteractions(offersMenu: Bool = true) -> TextLinkInteractions {
        TextLinkInteractions(menuItems: { location in
            guard offersMenu, let path = GraphiteOpenLink.zoomedImagePath(of: location) else { return [] }
            return offeredCommands(for: path).map { command in
                TextLinkMenuItem(title: title(of: command), systemImage: command.systemImage) { perform(command, on: path) }
            }
        }, openWithModifiers: { location, modifiers in
            guard let path = GraphiteOpenLink.zoomedImagePath(of: location) else { return false }
            return open(path, clickedWith: modifiers)
        })
    }
}

extension ReadingNoteLinkOpening {
    /// What the links of a text do for links to notes and web pages: their menu on the Mac, and ⌘-click to a new tab.
    @MainActor var textLinkInteractions: TextLinkInteractions {
        TextLinkInteractions(menuItems: { location in
            menuItems(for: location).map { item in TextLinkMenuItem(title: item.title, systemImage: item.systemImage, action: item.perform) }
        }, openWithModifiers: { location, modifiers in open(location, clickedWith: modifiers) })
    }
}

extension TextLinkInteractions {
    /// Several hosts' interactions, each answering its own links: a link's menu is the first one offered, and a click
    /// with modifier keys goes to the first that takes it. Nil when there are none.
    @MainActor static func combining(_ interactions: [TextLinkInteractions?]) -> TextLinkInteractions? {
        let interactions = interactions.compactMap { interaction in interaction }
        guard interactions.count > 1 else { return interactions.first }
        return TextLinkInteractions(menuItems: { location in
            interactions.lazy.map { interaction in interaction.menuItems(location) }.first { items in !items.isEmpty } ?? []
        }, openWithModifiers: { location, modifiers in
            interactions.contains { interaction in interaction.openWithModifiers(location, modifiers) }
        }, textMenuItems: { interactions.flatMap { interaction in interaction.textMenuItems() } })
    }
}

extension RenderedBlockMenuContext {
    /// Edit Source, at the end of the menu of a text the block draws: on the Mac the text answers the click, not the block.
    var textLinkInteractions: TextLinkInteractions {
        TextLinkInteractions(menuItems: { _ in [] }, openWithModifiers: { _, _ in false }, textMenuItems: { [weak self] in
            guard let revealSource = self?.revealSource else { return [] }
            return [TextLinkMenuItem(title: RenderedBlockEditSourceMenu.title, systemImage: RenderedBlockEditSourceMenu.symbolName) { revealSource() }]
        })
    }
}

extension ReadingPictureHover {
    /// What the reading view's text tells of the pointer on its links: the picture buttons
    /// of `self` and the preview cards of `previews`, each where it is set. Nil when neither
    /// is: the texts then do not follow the pointer.
    static func linkHoverAction(pictures: ReadingPictureHover?, previews: (ReadingLinkPreviews, LinkPreviewModel)?, sourceNote: VaultPath) -> TextLinkHoverAction? {
        guard pictures != nil || previews != nil else { return nil }
        let linkPreviews = previews?.0
        return TextLinkHoverAction { [weak pictures, weak previewModel = previews?.1] hover in
            switch hover {
            case .entered(let location, let frame):
                pictures?.pointerEntered(location, frame: frame)
                if let linkPreviews, let previewModel { linkPreviews.pointerEntered(location, frame: frame, sourceNote: sourceNote, model: previewModel) }
            case .exited:
                pictures?.pointerLeftLink()
                if let linkPreviews, let previewModel { linkPreviews.pointerLeft(model: previewModel) }
            case .pressed(let location, let frame):
                if let linkPreviews, let previewModel { linkPreviews.press(location, frame: frame, sourceNote: sourceNote, model: previewModel) }
            }
        }
    }
}

/// An image or drawing on its own line in reading view.
private struct ReadingImageBlock: View {
    let blockIdentifier: String
    let path: VaultPath
    let location: URL
    let displaySize: EmbedDisplaySize?
    let version: Int
    @Environment(\.readingImageActions) private var imageActions
    @Environment(\.embeddedImageColumnWidth) private var columnWidth
    @Environment(\.embeddedImageMaximumHeight) private var maximumHeight
    @Environment(\.embeddedImageZoomScale) private var zoomScale
    @Environment(\.displayScale) private var displayScale
    @Environment(\.readingPicturesAhead) private var picturesAhead
    @State private var loadedThumbnail: ReadingThumbnail?
    @State private var didFail = false

    /// The `|width` the note gives, zoomed with the text.
    private var shownDisplaySize: EmbedDisplaySize? { displaySize?.scaled(by: zoomScale) }

    private var displayPixelWidth: Int? { displayPixelWidth(ofPictureSized: displaySize) }

    private func displayPixelWidth(ofPictureSized displaySize: EmbedDisplaySize?) -> Int? {
        EmbeddedImageDisplayWidth.pixelWidth(columnWidth: columnWidth, displaySize: displaySize?.scaled(by: zoomScale), displayScale: displayScale)
    }

    var body: some View {
        Group {
            if let thumbnail = loadedThumbnail ?? (didFail ? nil : ReadingImageCache.shared.lastThumbnail(for: location, kind: .block, displayPixelWidth: displayPixelWidth)) {
                EmbeddedImageView(image: thumbnail.image, aspectRatio: thumbnail.aspectRatio,
                                  displayWidth: EmbeddedImageDisplayWidth.width(ofAspectRatio: thumbnail.aspectRatio, displaySize: shownDisplaySize,
                                                                                        maximumHeight: maximumHeight),
                                  isDrawing: thumbnail.isEditableDrawing,
                                  edit: thumbnail.isEditableDrawing ? imageActions?.editDrawing.map { editDrawing in { editDrawing(path) } } : nil,
                                  view: imageActions.map { imageActions in { imageActions.viewImage(path) } },
                                  drawOnImage: DrawableImages.canDrawOn(path) ? imageActions?.drawOnImage.map { drawOnImage in { drawOnImage(path) } } : nil,
                                  path: path, tabOpening: imageActions?.tabOpening)
            } else if didFail {
                Label("“\(path.name)” can't be shown.", systemImage: "photo").font(.callout).foregroundStyle(.secondary)
            } else {
                ReadingPicturePlaceholder(aspectRatio: ReadingPictureShapes.shared.aspectRatio(of: location), displaySize: shownDisplaySize,
                                          maximumHeight: maximumHeight)
                    .tellsNoteWhileUndrawn(true)
            }
        }
        .task(id: "\(location.path)-\(version)-\(displayPixelWidth ?? 0)") {
            do {
                let hadPicture = loadedThumbnail != nil
                    || ReadingImageCache.shared.lastThumbnail(for: location, kind: .block, displayPixelWidth: displayPixelWidth) != nil
                let thumbnail = try await ReadingImageCache.shared.thumbnail(for: location, kind: .block, displayPixelWidth: displayPixelWidth)
                // A run replaced by a newer one (the note's width changed) neither fails nor shows its picture.
                guard !Task.isCancelled else { return }
                // Fades in over the room kept for it; a picture shown at once from the cache has nothing to fade from.
                let isInKeptRoom = !hadPicture && ReadingPictureShapes.shared.aspectRatio(of: location) != nil
                withAnimation(isInKeptRoom ? GraphiteMotion.spring(for: .control) : nil) { loadedThumbnail = thumbnail }
                didFail = false
            } catch {
                // A task cancelled while it waited for a decoding slot ends in an error; it is not a failure of the picture.
                if !Task.isCancelled { didFail = true }
            }
            await picturesAhead?.decodeNeighbors(ofBlockWithIdentifier: blockIdentifier, displayScale: displayScale, zoomScale: zoomScale,
                                                 pixelWidth: displayPixelWidth(ofPictureSized:))
        }
    }
}

extension ObsidianMarkdownParser {
    /// The reading view's colour and background markers (`ReadingMarkers`), a span's or the Colors feature's, drawn so
    /// they read on a light page and a dark one.
    static func applyNoteColorMarkers(to attributed: inout AttributedString) {
        applyMarkers(start: ReadingMarkers.colorStartMarker, hexEnd: ReadingMarkers.colorHexEndMarker, end: ReadingMarkers.colorEndMarker, to: &attributed) { hex, range, text in
            if let color = PlatformColor.legibleNoteText(hex: hex) { text[range].foregroundColor = Color(color) }
        }
        applyMarkers(start: ReadingMarkers.backgroundStartMarker, hexEnd: ReadingMarkers.colorHexEndMarker, end: ReadingMarkers.backgroundEndMarker,
                     to: &attributed) { hex, range, text in
            guard let color = PlatformColor.noteBackground(hex: hex) else { return }
            text[range][RoundedRunBackgroundAttribute.self] = RoundedRunBackground(color: Color(color), cornerRadius: 3, horizontalPadding: 1)
        }
    }

    /// The reading view's size markers (`<small>`, `<font size>`, a `font-size`): the run's font is scaled where it is
    /// drawn, from the font of its block (a heading, a table cell; Textual patch 39), and a size in a size multiplies.
    static func applyFontScaleMarkers(to attributed: inout AttributedString) {
        applyMarkers(start: ReadingMarkers.fontScaleStartMarker, hexEnd: ReadingMarkers.colorHexEndMarker, end: ReadingMarkers.fontScaleEndMarker,
                     to: &attributed) { scaleText, range, text in
            let scale = Double(scaleText) ?? 1, runScales = text[range].runs.map { run in (run.range, run[FontScaleAttribute.self] ?? 1) }
            for (runRange, runScale) in runScales { text[runRange][FontScaleAttribute.self] = runScale * scale }
        }
    }
}

/// A reading view heading's scale over the text, as the environment's `headingGrowth` lets it grow.
struct HeadingGrowthScale: ViewModifier {
    let level: Int
    let theme: NoteThemeStyle?
    @Environment(\.headingGrowth) private var setGrowth
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let growth = HeadingGrowth.shown(setFor: setGrowth, dynamicTypeSize: dynamicTypeSize)
        content.textual.fontScale(HeadingTypography.shownScale(level: level, theme: theme, growth: growth))
    }
}

extension TextCopiedLink {
    init(_ link: ReadingCopiedLink) {
        switch link {
        case .address(let location): self = .address(location)
        case .note(let target): self = .note(target: target)
        case .unlinked: self = .unlinked
        case .text(let text): self = .text(text)
        }
    }
}
