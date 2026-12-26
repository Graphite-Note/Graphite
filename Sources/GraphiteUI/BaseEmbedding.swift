/**
 * File: BaseEmbedding.swift
 * -------------------------
 * Layer: UI
 * Description: What a base inside a note needs from the app, and the code block and embed views that show it.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 27/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteIndex

extension VaultIndex: BaseRelationLookup {
    nonisolated func relationValues(of key: String, limit: Int) async throws -> [String] {
        try await propertyValues(of: key, matching: "", limit: limit).map(\.value)
    }
}

extension VaultIndex: BaseCloudFiles {}

extension VaultIndex: BaseVaultLookup {
    nonisolated func notePaths() async throws -> [VaultPath] {
        try await fileEntries().map(\.path).filter { path in DocumentKind(path: path) == .markdown }
    }

    nonisolated func tagChoices(limit: Int) async throws -> [BaseCountedChoice] {
        try await tags(matching: "", limit: limit).map { count in BaseCountedChoice(text: count.tag, noteCount: count.fileCount) }
    }

    nonisolated func valueChoices(of propertyName: String, limit: Int) async throws -> [BaseCountedChoice] {
        try await propertyValues(of: propertyName, matching: "", limit: limit).map { count in
            BaseCountedChoice(text: count.value, noteCount: count.fileCount)
        }
    }

    /// Detached: the record provider's lookups read the index's database synchronously, as a query run's do.
    nonisolated func records(passing filter: BaseFilter, environment: BaseEvaluationEnvironment, contextPath: VaultPath,
                             limit: Int) async throws -> [BaseFileRecord] {
        let definition = BaseDefinition(filters: filter, views: [BaseView(id: 0, type: .table, name: "Table")])
        let provider = baseRecordProvider
        return try await Task.detached(priority: .userInitiated) { () throws -> [BaseFileRecord] in
            let thisRecord = try await self.baseRecord(at: contextPath)
                ?? BaseFileRecord(path: contextPath, size: 0, createdDate: environment.now, modifiedDate: environment.now)
            let prefilter = BaseRecordPrefilter.extract(from: [filter], definition: definition, environment: environment, thisRecord: thisRecord,
                                                        provider: provider)
            let records = try await self.baseRecords(matching: prefilter, contents: .everything).records
            let engine = BaseQueryEngine(definition: definition, environment: environment, thisRecord: thisRecord, provider: provider)
            let matchingPaths = Set(engine.run(viewIndex: 0, records: records, sortOverride: nil).groups.flatMap(\.rows).map(\.path))
            return Array(records.lazy.filter { record in matchingPaths.contains(record.path) }.prefix(limit))
        }.value
    }
}

/// The vault's files and index as a base reads them, for work that runs a base away from its pane (Calendar Copy): it
/// builds the base's model, so its holder need not know the index (Docs/solid/rewrite-foundations.md
/// section 3.3 rule 3).
struct BaseVaultAccess: Sendable {
    let store: VaultStore
    let index: VaultIndex

    @MainActor
    func model(of basePath: VaultPath, preferredViewName: String? = nil) -> BaseDocumentModel {
        BaseDocumentModel(source: .file(basePath), contextPath: basePath, store: store, index: index, preferredViewName: preferredViewName)
    }
}

/// What a base inside a note needs from the app. Build one per open note and pass it
/// to `BaseCodeBlockView` / `BaseFileEmbedView`, directly or through the environment.
public struct BaseEmbedContext {
    public let store: VaultStore
    public let index: VaultIndex
    /// The note the base is written in; `this` in its formulas.
    public private(set) var embeddingNote: VaultPath
    /// Change it after vault files or the index change, so the bases run again.
    public let contentVersion: Int
    /// Which files changed for `contentVersion`, when known.
    public let contentChange: BaseContentChange?
    public let isIndexComplete: Bool
    public let open: (VaultPath) -> Void
    public let filesChanged: ([VaultPath]) -> Void
    /// Opens a base on its own at the named view, for an embed's Open Base; nil opens the
    /// base file with `open`, on its first view.
    public let openBase: ((VaultPath, String?) -> Void)?
    /// Keeps the results of bases scrolled out of sight; see `EmbeddedBaseModelCache`.
    public let modelCache: EmbeddedBaseModelCache?
    /// Links notes in a relation and makes new notes from a view; nil offers neither.
    public let noteServices: BaseNoteServices?

    public init(store: VaultStore, index: VaultIndex, embeddingNote: VaultPath, contentVersion: Int, contentChange: BaseContentChange? = nil,
        isIndexComplete: Bool,
                open: @escaping (VaultPath) -> Void, filesChanged: @escaping ([VaultPath]) -> Void = { _ in },
                openBase: ((VaultPath, String?) -> Void)? = nil, modelCache: EmbeddedBaseModelCache? = nil, noteServices: BaseNoteServices? = nil) {
        self.store = store
        self.index = index
        self.embeddingNote = embeddingNote
        self.contentVersion = contentVersion
        self.contentChange = contentChange
        self.isIndexComplete = isIndexComplete
        self.open = open
        self.filesChanged = filesChanged
        self.openBase = openBase
        self.modelCache = modelCache
        self.noteServices = noteServices
    }

    /// What the bases of the note at `path` need where that note is shown inside another one or on a card: `this` is the
    /// note they are written in, as in Obsidian, not the one around it.
    func context(ofNoteEmbeddedAt path: VaultPath) -> BaseEmbedContext {
        var embeddedNoteContext = self
        embeddedNoteContext.embeddingNote = path
        return embeddedNoteContext
    }
}

private struct BaseEmbedContextKey: EnvironmentKey {
    /// Computed, so no shared mutable default exists.
    static var defaultValue: BaseEmbedContext? { nil }
}

extension EnvironmentValues {
    /// Set on a reading view so the bases inside it can run. Nil shows base YAML as text.
    public var baseEmbedContext: BaseEmbedContext? {
        get { self[BaseEmbedContextKey.self] }
        set { self[BaseEmbedContextKey.self] = newValue }
    }

    /// What a base shown here uses to link notes and make new ones; nil offers neither.
    @Entry var baseNoteServices: BaseNoteServices? = nil
}

/// A ```` ```base ```` code block in a note: the live base when a context is available
/// (argument first, then the environment), otherwise its YAML as text, so the block is
/// never blank when Bases are unavailable or turned off.
public struct BaseCodeBlockView: View {
    private let yaml: String
    private let context: BaseEmbedContext?
    @Environment(\.baseEmbedContext) private var environmentContext
    @Environment(\.printedNestedBases) private var printedBases
    @Environment(\.printedEmbeddedNote) private var printedEmbeddedNote

    public init(yaml: String, context: BaseEmbedContext? = nil) {
        self.yaml = yaml
        self.context = context
    }

    public var body: some View {
        if let printedBases {
            // On paper, inside a callout or an embedded note: run before drawing.
            NotePDFNestedBaseView(base: printedBases[PrintedBaseKey(source: .inline(yaml), viewName: nil, embeddedNote: printedEmbeddedNote)], name: "Base")
        } else if let activeContext = context ?? environmentContext {
            EmbeddedBaseView(yaml: yaml, embeddingNote: activeContext.embeddingNote, store: activeContext.store, index: activeContext.index,
                             contentVersion: activeContext.contentVersion, contentChange: activeContext.contentChange,
                                 isIndexComplete: activeContext.isIndexComplete,
                             open: activeContext.open, filesChanged: activeContext.filesChanged, modelCache: activeContext.modelCache)
                .environment(\.baseNoteServices, activeContext.noteServices)
                .modifier(BaseMenusInNoteBlock())
        } else {
            Text(yaml)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

/// An embedded `.base` file (`![[Books.base#Gallery]]`), starting on the named view.
/// Without a context it shows a button that opens the base file.
public struct BaseFileEmbedView: View {
    private let path: VaultPath
    private let viewName: String?
    private let context: BaseEmbedContext?
    private let openWithoutContext: ((VaultPath) -> Void)?
    @Environment(\.baseEmbedContext) private var environmentContext
    @Environment(\.printedNestedBases) private var printedBases
    @Environment(\.printedEmbeddedNote) private var printedEmbeddedNote

    public init(path: VaultPath, viewName: String?, context: BaseEmbedContext? = nil, openWithoutContext: ((VaultPath) -> Void)? = nil) {
        self.path = path
        self.viewName = viewName
        self.context = context
        self.openWithoutContext = openWithoutContext
    }

    public var body: some View {
        if let printedBases {
            // On paper, inside a callout or an embedded note: run before drawing.
            NotePDFNestedBaseView(base: printedBases[PrintedBaseKey(source: .file(path), viewName: viewName, embeddedNote: printedEmbeddedNote)],
                                  name: path.name)
        } else if let activeContext = context ?? environmentContext {
            EmbeddedBaseView(basePath: path, viewName: viewName, embeddingNote: activeContext.embeddingNote, store: activeContext.store, index: activeContext.index,
                             contentVersion: activeContext.contentVersion, contentChange: activeContext.contentChange,
                                 isIndexComplete: activeContext.isIndexComplete,
                             open: activeContext.open, openBase: activeContext.openBase, filesChanged: activeContext.filesChanged,
                             modelCache: activeContext.modelCache)
                .environment(\.baseNoteServices, activeContext.noteServices)
                .modifier(BaseMenusInNoteBlock())
        } else if let openWithoutContext {
            Button { openWithoutContext(path) } label: {
                Label(path.name + (viewName.map { name in " › " + name } ?? ""), systemImage: "tablecells")
            }
            .buttonStyle(.borderless)
        } else {
            Label(path.name + (viewName.map { name in " › " + name } ?? ""), systemImage: "tablecells").foregroundStyle(.secondary)
        }
    }
}

/// A base in Live Preview: tells the note's block where it is drawn, so that a right-click on a row, a card or a column's
/// header opens the menu it has in reading view and in the base's own tab. The block's Edit Source had taken its place.
struct BaseMenusInNoteBlock: ViewModifier {
    @Environment(\.renderedBlockMenuContext) private var blockMenuContext
    @State private var identifier = UUID()

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .onGeometryChange(for: CGRect.self) { geometry in
                geometry.frame(in: .named(LivePreviewTableEditor.blockCoordinateSpaceName))
            } action: { [blockMenuContext, identifier] frame in
                blockMenuContext?.contentMenuFrames[identifier] = frame
            }
            .onDisappear { blockMenuContext?.contentMenuFrames[identifier] = nil }
        #else
        content
        #endif
    }
}

/// The height of a base inside a note that does not grow with its rows: the embed's
/// default height, or for a map the plugin's `mapHeight` plus the toolbar above it.
struct BaseEmbeddedHeight: ViewModifier {
    /// The toolbar above an embedded map.
    static let mapToolbarHeight: CGFloat = 48
    /// Narrower notes (a phone) get a map no taller than it is wide.
    static let compactWidthThreshold: CGFloat = 600
    /// The lowest a narrow note makes a map, which keeps a few streets in sight.
    static let minimumCompactMapHeight: CGFloat = 200

    /// Nil when the base grows with its rows instead.
    let defaultHeight: CGFloat?
    /// The map's `mapHeight`, when the view is a map.
    let configuredMapHeight: CGFloat?
    /// The note's width, nil until the base is first laid out.
    @State private var availableWidth: CGFloat?

    func body(content: Content) -> some View {
        content
            .frame(height: height)
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in availableWidth = width }
    }

    private var height: CGFloat? {
        guard let defaultHeight else { return nil }
        guard let configuredMapHeight else { return defaultHeight }
        return Self.mapHeight(configuredHeight: configuredMapHeight, availableWidth: availableWidth) + Self.mapToolbarHeight
    }

    /// A `mapHeight` chosen on a wide screen would fill a phone's, leaving no room beside
    /// the map for the finger that scrolls the note, so a narrow note caps it at its width.
    static func mapHeight(configuredHeight: CGFloat, availableWidth: CGFloat?) -> CGFloat {
        guard let availableWidth, availableWidth.isFinite, availableWidth > 0, availableWidth < compactWidthThreshold else { return configuredHeight }
        return min(configuredHeight, max(minimumCompactMapHeight, availableWidth.rounded(.down)))
    }
}
