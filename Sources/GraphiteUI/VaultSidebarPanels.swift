/**
 * File: VaultSidebarPanels.swift
 * ------------------------------
 * Layer: UI
 * Description: What the left sidebar lists, as the tabs of Obsidian's left sidebar.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.19
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the left sidebar lists, as the tabs of Obsidian's left sidebar.
enum SidebarPanel: String, CaseIterable, Identifiable {
    case files, tags, properties, bookmarks, calendar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .files: "Files"
        case .tags: "Tags"
        case .properties: "Properties"
        case .bookmarks: "Bookmarks"
        case .calendar: "Calendar"
        }
    }

    var systemImage: String {
        switch self {
        case .files: "folder"
        case .tags: "tag"
        // A plain list on every platform: a list in a rectangle read as a document beside the Files symbol (iPhone reviews
        // of 2026-12-02 and 2026-12-03), and the Mac and the iPad show the same symbols side by side.
        case .properties: "list.bullet"
        case .bookmarks: "bookmark"
        case .calendar: "calendar"
        }
    }

    /// The version of the index the panel's list is read again for. The Tags and Properties lists
    /// total every tag and property of the vault, which typing in a note's text does not change.
    func reloadVersion(indexVersion: Int, structureVersion: Int) -> Int {
        switch self {
        // The calendar marks the days that have a daily note, which only a new, moved or deleted file changes.
        case .tags, .properties, .calendar: structureVersion
        case .files, .bookmarks: indexVersion
        }
    }

    /// The core plugin that provides the panel; the file list is always there.
    var plugin: CorePlugin? {
        switch self {
        case .files: nil
        case .tags: .tags
        case .properties: .properties
        case .bookmarks: .bookmarks
        case .calendar: .calendar
        }
    }
}

extension VaultListSortOrder {
    /// Obsidian's wording, such as "Tag name (A to Z)".
    func title(naming noun: String) -> String {
        switch self {
        case .nameAscending: "\(noun) name (A to Z)"
        case .nameDescending: "\(noun) name (Z to A)"
        case .frequencyDescending: "Frequency (high to low)"
        case .frequencyAscending: "Frequency (low to high)"
        }
    }
}

extension PropertyType {
    /// The names Obsidian's type menu uses.
    var title: String {
        switch self {
        case .text: "Text"
        case .multitext: "List"
        case .number: "Number"
        case .checkbox: "Checkbox"
        case .date: "Date"
        case .datetime: "Date & Time"
        case .tags: "Tags"
        case .aliases: "Aliases"
        }
    }

    /// Obsidian's icons for each type.
    var systemImage: String {
        switch self {
        case .text: "text.alignleft"
        case .multitext: "list.bullet"
        case .number: "number"
        case .checkbox: "checkmark.square"
        case .date: "calendar"
        case .datetime: "clock"
        case .tags: "tag"
        case .aliases: "arrow.turn.up.right"
        }
    }

    /// The types a property can be given; tags and aliases belong to their own names.
    static var assignable: [PropertyType] { [.text, .multitext, .number, .checkbox, .date, .datetime] }
}

/// Per-device settings of the Tags and Properties views, kept as Obsidian keeps them in
/// its workspace rather than in the vault.
enum SidebarPanelSettingKey {
    static let panel = "sidebarPanel"
    static let tagSortOrder = "tagsViewSortOrder"
    static let showsNestedTags = "tagsViewShowsNestedTags"
    static let propertySortOrder = "propertiesViewSortOrder"
    /// Whether the bookmarks above a phone's files are unfolded (`FileListPhoneBookmarks`); a key of Graphite's own.
    static let showsBookmarksAboveFiles = "GraphiteShowsBookmarksAboveFiles"
}

// MARK: Loading

/// What the Tags and Properties views list. It is loaded by the sidebar's list itself:
/// inside a `List`, a section's modifiers apply to each of its rows, so a section could
/// never load its first rows, and would load once per row after that.
@MainActor @Observable
final class VaultOverviewModel {
    var tagCounts: [TagCount] = [] { didSet { if tagCounts != oldValue { tagTreeCache = nil } } }
    var hasLoadedTags = false
    var properties: [PropertySummary] = []
    var hasLoadedProperties = false
    /// The property the phone's list of properties shows the values of (`VaultPropertyValuesList`).
    private(set) var openedProperty: PropertySummary?
    /// The property whose Rename alert is shown.
    var renamedProperty: PropertySummary?
    var newPropertyName = ""
    /// The bookmark whose name is a field in its row, and whether New Group's alert is shown.
    var renamedBookmark: Bookmark?
    var newBookmarkTitle = ""
    var isCreatingBookmarkGroup = false

    /// Shows New Group's alert with an empty name.
    func askForNewBookmarkGroup() {
        newBookmarkTitle = ""
        isCreatingBookmarkGroup = true
    }

    /// Shows a property's values, or every property again for nil, as whenever a panel is asked for: the list of properties
    /// opened on the property looked at last.
    func openProperty(_ property: PropertySummary?) {
        if openedProperty != property { openedProperty = property }
    }

    private var loadedVaultIdentifier: UUID?
    /// The nested tags last built, kept until the counts or the order change: building them sorts
    /// every level by name, and the Tags view asks at each of its updates.
    @ObservationIgnored private var tagTreeCache: (order: VaultListSortOrder, nodes: [TagTreeNode])?

    /// `tagCounts` nested, each level in `order`.
    func tagTree(sortedBy order: VaultListSortOrder) -> [TagTreeNode] {
        if let tagTreeCache, tagTreeCache.order == order { return tagTreeCache.nodes }
        let nodes = TagTree.nodes(from: tagCounts.map { count in (count.tag, count.fileCount) }, sortedBy: order)
        tagTreeCache = (order, nodes)
        return nodes
    }

    func load(_ panel: SidebarPanel, workspace: WorkspaceModel, showsNestedTags: Bool) async {
        // Another vault's lists must not show while this one's load.
        if loadedVaultIdentifier != workspace.currentVaultIdentifier {
            loadedVaultIdentifier = workspace.currentVaultIdentifier
            tagCounts = []; hasLoadedTags = false
            properties = []; hasLoadedProperties = false; openedProperty = nil
        }
        do {
            switch panel {
            // The calendar panel loads its own days and events (`CalendarPanelModel`).
            case .files, .calendar: return
            case .bookmarks:
                // The file may have changed in Obsidian and synced.
                await workspace.reloadBookmarks()
            case .tags:
                tagCounts = try await workspace.vaultTags(nested: showsNestedTags)
                hasLoadedTags = true
            case .properties:
                properties = try await workspace.vaultProperties()
                hasLoadedProperties = true
            }
        } catch is CancellationError {
        } catch { workspace.errorMessage.report(error) }
    }
}

/// What a sidebar panel lists, as far as the vault decides it: another value has the panel load its list again.
struct SidebarPanelContents: Equatable {
    let panel: SidebarPanel
    let contentVersion: Int
    let propertyTypesVersion: Int
    let vaultIdentifier: UUID?
}

extension WorkspaceModel {
    func sidebarContents(of panel: SidebarPanel) -> SidebarPanelContents {
        SidebarPanelContents(panel: panel, contentVersion: panel.reloadVersion(indexVersion: indexVersion, structureVersion: structureVersion),
                             propertyTypesVersion: propertyTypesVersion, vaultIdentifier: currentVaultIdentifier)
    }
}

/// Loads what the shown panel lists, again when the vault's index or the panel's settings change. A modifier of its own,
/// so that neither an index version nor the setting updates the sidebar: a view with an `@AppStorage` property is updated
/// each time its parent is, whether the setting changed or not.
struct SidebarPanelLoading: ViewModifier {
    let contents: () -> SidebarPanelContents
    let load: (_ showsNestedTags: Bool) async -> Void
    @AppStorage(SidebarPanelSettingKey.showsNestedTags) private var showsNestedTags = true

    private struct Request: Equatable {
        let contents: SidebarPanelContents
        let showsNestedTags: Bool
    }

    func body(content: Content) -> some View {
        content.task(id: Request(contents: contents(), showsNestedTags: showsNestedTags)) { await load(showsNestedTags) }
    }
}

extension View {
    /// Obsidian's Rename for a property in the Properties view, renaming it in every note.
    func propertyRenameAlert(_ overview: VaultOverviewModel, workspace: WorkspaceModel) -> some View {
        alert("Rename Property", isPresented: Binding(get: { overview.renamedProperty != nil }, set: { isPresented in if !isPresented { overview.renamedProperty = nil } })) {
            TextField("Name", text: Binding(get: { overview.newPropertyName }, set: { name in overview.newPropertyName = name }))
                .literalTextEntry()
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                guard let renamedProperty = overview.renamedProperty else { return }
                let key = renamedProperty.key, name = overview.newPropertyName
                Task { await workspace.renameProperty(key, to: name) }
            }
        } message: {
            if let renamedProperty = overview.renamedProperty {
                Text("“\(renamedProperty.key)” is renamed in \(renamedProperty.fileCount == 1 ? "the note" : "all \(renamedProperty.fileCount) notes") that use it.")
            }
        }
    }
}

// MARK: Properties

/// Obsidian's Properties view: every property in the vault with its type and the notes
/// using it. Tapping one searches for it, or on a phone lists its values; its menu changes its type or renames it in
/// every note.
struct VaultPropertiesList: View {
    @Bindable var workspace: WorkspaceModel
    let overview: VaultOverviewModel
    /// Whether a tap lists the property's values (`VaultPropertyValuesList`) rather than searching for it.
    var opensValues = false
    @AppStorage(SidebarPanelSettingKey.propertySortOrder) private var sortOrder = VaultListSortOrder.frequencyDescending

    var body: some View {
        Section {
            ForEach(sortOrder.sorted(overview.properties, name: \.key, count: \.fileCount)) { property in
                VaultPropertyRow(property: property, opensValues: opensValues) { choose(property) }
                    #if os(macOS)
                    .macSidebarRow()
                    #endif
                    .contextMenu { menu(for: property) }
            }
            if !overview.hasLoadedProperties {
                ProgressView().frame(maxWidth: .infinity)
            } else if overview.properties.isEmpty && workspace.indexScan.isIndexUsable {
                Text("No properties in this vault yet. Add them to a note from its Properties.")
                    .foregroundStyle(GraphiteChrome.explanatoryText).wrappingInList()
            }
        } footer: {
            Group {
                if !workspace.indexScan.isIndexUsable { Text("Still reading the vault; more properties may appear.").wrappingInList() }
            }
            .explanatoryFooterText()
        }
    }

    private func choose(_ property: PropertySummary) {
        guard opensValues else { return workspace.searchForProperty(property.key) }
        withAnimation(GraphiteMotion.animation(for: .control)) { overview.openProperty(property) }
    }

    @ViewBuilder private func menu(for property: PropertySummary) -> some View {
        Button("Search", systemImage: "magnifyingglass") { workspace.searchForProperty(property.key) }
        // Obsidian gives tags, aliases and cssclasses their types by name.
        if NoteProperties.defaultType(forKey: property.key.lowercased()) == nil {
            Picker(selection: Binding(get: { property.type }, set: { type in Task { await workspace.setPropertyType(type, forKey: property.key) } })) {
                ForEach(PropertyType.assignable) { type in Label(type.title, systemImage: type.systemImage).tag(type) }
            } label: {
                Label("Type in Every Note", systemImage: property.type.systemImage)
            }
            .pickerStyle(.menu)
        }
        Button("Rename…", systemImage: "pencil") {
            overview.newPropertyName = property.key
            overview.renamedProperty = property
        }
    }
}

private struct VaultPropertyRow: View {
    let property: PropertySummary
    let opensValues: Bool
    let search: () -> Void

    var body: some View {
        Button(action: search) {
            HStack {
                Label(property.key, systemImage: property.type.systemImage).lineLimit(1)
                Spacer(minLength: 8)
                Text(property.fileCount, format: .number).font(.callout.monospacedDigit()).foregroundStyle(GraphiteChrome.explanatoryText)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("\(property.type.title). " + (opensValues ? "Lists its values" : "Searches for notes with this property"))
    }
}

// MARK: Bookmarks

extension View {
    /// New Group, shared with Obsidian's Bookmarks; a bookmark is renamed in its row (`BookmarkNameField`).
    func bookmarkAlerts(_ overview: VaultOverviewModel, workspace: WorkspaceModel) -> some View {
        let title = Binding(get: { overview.newBookmarkTitle }, set: { title in overview.newBookmarkTitle = title })
        return alert("New Bookmark Group", isPresented: Binding(get: { overview.isCreatingBookmarkGroup }, set: { isPresented in overview.isCreatingBookmarkGroup = isPresented })) {
            TextField("Name", text: title)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let newTitle = overview.newBookmarkTitle
                Task { await workspace.addBookmarkGroup(named: newTitle) }
            }
        }
    }
}

/// Obsidian's Bookmarks view: notes (or a heading or block in one), folders, searches and
/// groups of them, from the vault's `.obsidian/bookmarks.json`.
struct VaultBookmarksList: View {
    @Bindable var workspace: WorkspaceModel
    let overview: VaultOverviewModel
    @State private var expandedGroups: Set<String> = []

    var body: some View {
        Section {
            BookmarkRows(bookmarks: workspace.bookmarks.items, workspace: workspace, overview: overview, expandedGroups: $expandedGroups)
            if workspace.bookmarks.items.isEmpty {
                BookmarksEmptyText()
            }
        }
    }
}

/// How to bookmark something, where there are no bookmarks to list.
struct BookmarksEmptyText: View {
    var body: some View {
        Text("No bookmarks yet. Bookmark a note from its More menu, or a file or folder from its menu in Files. Bookmarks are shared with Obsidian.")
            .foregroundStyle(GraphiteChrome.explanatoryText).wrappingInList()
    }
}

/// The vault's bookmarks as rows of a list: under the Bookmarks panel, and above a phone's files (`FileListPhoneBookmarks`).
struct BookmarkRows: View {
    let bookmarks: [Bookmark]
    /// How deep the rows are among a phone's files, which they are then drawn as; nil in the Bookmarks panel.
    var fileListDepth: Int?
    @Bindable var workspace: WorkspaceModel
    let overview: VaultOverviewModel
    @Binding var expandedGroups: Set<String>

    var body: some View {
        ForEach(IdentifiedBookmark.rows(of: bookmarks)) { identified in
            let bookmark = identified.bookmark
            if bookmark.type == "group", let fileListDepth {
                fileListGroup(bookmark, depth: fileListDepth)
            } else if bookmark.type == "group" {
                DisclosureGroup(isExpanded: Binding(get: { expandedGroups.contains(bookmark.id) }, set: { expands in
                    if expands { expandedGroups.insert(bookmark.id) } else { expandedGroups.remove(bookmark.id) }
                })) {
                    BookmarkRows(bookmarks: bookmark.children, workspace: workspace, overview: overview, expandedGroups: $expandedGroups)
                } label: {
                    if overview.renamedBookmark == bookmark {
                        Label { nameField(for: bookmark) } icon: { Image(systemName: "rectangle.stack") }
                    } else {
                        Label(bookmark.displayTitle, systemImage: "rectangle.stack").lineLimit(1)
                            .contextMenu { menu(for: bookmark) }
                            .rowHoverHighlight()
                    }
                }
            } else if overview.renamedBookmark == bookmark {
                BookmarkRowLabel(symbol: bookmark.sidebarSystemImage, fileListDepth: fileListDepth) { nameField(for: bookmark) }
            } else {
                BookmarkRow(bookmark: bookmark, fileListDepth: fileListDepth, workspace: workspace)
                    .contextMenu { menu(for: bookmark) }
                    .rowHoverHighlight()
                    .modifier(BookmarkRowSwipe { workspace.swipeBookmarkAway(bookmark) })
            }
        }
    }

    /// A group above a phone's files: a folder's row, and its bookmarks as the folder's contents.
    @ViewBuilder private func fileListGroup(_ group: Bookmark, depth: Int) -> some View {
        let isExpanded = expandedGroups.contains(group.id)
        if overview.renamedBookmark == group {
            BookmarkRowLabel(symbol: "rectangle.stack", isFolder: true, fileListDepth: depth) { nameField(for: group) }
        } else {
            FileListFoldingRow(title: group.displayTitle, symbol: "rectangle.stack", depth: depth, isExpanded: isExpanded) {
                withAnimation(GraphiteMotion.animation(for: .control)) {
                    if isExpanded { expandedGroups.remove(group.id) } else { expandedGroups.insert(group.id) }
                }
            }
            .contextMenu { menu(for: group) }
        }
        if isExpanded {
            BookmarkRows(bookmarks: group.children, fileListDepth: depth + 1, workspace: workspace, overview: overview, expandedGroups: $expandedGroups)
        }
    }

    /// The bookmark's name as a field in its row, as files are renamed in theirs. An empty name shows the note, folder or
    /// search itself, as Obsidian's Bookmarks do.
    private func nameField(for bookmark: Bookmark) -> some View {
        InPlaceNameField(initialText: bookmark.title ?? "", prompt: bookmark.displayTitle, rename: { title in
            if overview.renamedBookmark == bookmark { overview.renamedBookmark = nil }
            Task { await workspace.renameBookmark(bookmark, to: title) }
        }, cancel: { if overview.renamedBookmark == bookmark { overview.renamedBookmark = nil } })
        .help("Leave the name empty to show the note, folder, or search itself.")
    }

    @ViewBuilder private func menu(for bookmark: Bookmark) -> some View {
        // A note no longer in the vault has nothing to open.
        if bookmark.type == "file", let path = bookmark.vaultPath, workspace.isInVault(path) {
            Button("Open in New Tab", systemImage: "plus.rectangle.on.rectangle") { Task { await workspace.open(bookmark, placement: .newTab) } }
            if let otherSideTitle = workspace.otherSideTitleIfOffered {
                Button(otherSideTitle, systemImage: "rectangle.split.2x1") { Task { await workspace.open(bookmark, placement: .otherGroup) } }
            }
            OpenInNewWindowButton { Task { await workspace.open(path, placement: .newWindow) } }
            Divider()
        }
        Button("Rename…", systemImage: "pencil") { overview.renamedBookmark = bookmark }
        Button(bookmark.type == "group" ? "Remove Group" : "Remove Bookmark", systemImage: "bookmark.slash", role: .destructive) {
            // A group's bookmarks come back with Undo, which a note being typed in would answer.
            if !bookmark.children.isEmpty { workspace.takeKeyboardFromNote(forUndoOf: .delete) }
            Task { await workspace.removeBookmark(bookmark) }
        }
    }
}

private struct BookmarkRow: View {
    let bookmark: Bookmark
    let fileListDepth: Int?
    @Bindable var workspace: WorkspaceModel
    @Environment(\.noteIcons) private var noteIcons
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        switch bookmark.type {
        case "file", "folder", "search", "graph":
            Button { Task { await workspace.open(bookmark) } } label: { label(subtitle: isMissing ? "Not in this vault" : nil).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .foregroundStyle(isMissing ? .secondary : .primary)
        case "url":
            if let url = bookmark.url.flatMap(URL.init(string:)) {
                Link(destination: url) { label(subtitle: nil) }.foregroundStyle(.primary)
            } else {
                label(subtitle: nil).foregroundStyle(.secondary)
            }
        default:
            // Another kind Obsidian shows; kept in the file, listed here.
            label(subtitle: "Opens in Obsidian").foregroundStyle(.secondary)
        }
    }

    private func label(subtitle: String?) -> some View {
        BookmarkRowLabel(symbol: fileListDepth == nil ? bookmark.sidebarSystemImage : bookmark.fileListSymbol, isFolder: bookmark.type == "folder",
                         noteIcon: bookmark.wholeFile.flatMap { path in noteIcons?.icon(of: path) }, fileListDepth: fileListDepth) {
            VStack(alignment: .leading, spacing: 2) {
                Text(bookmark.displayTitle)
                    .lineLimit(fileListDepth == nil ? 1 : FileTreeRowLabel<EmptyView, EmptyView>.nameLineLimit(at: dynamicTypeSize))
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(GraphiteChrome.explanatoryText) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isMissing: Bool {
        guard bookmark.type == "file" || bookmark.type == "folder" else { return false }
        return bookmark.vaultPath.map { path in !workspace.isInVault(path) } ?? true
    }
}

private extension Bookmark {
    /// The file bookmarked, when it is the file itself and no heading or block in it.
    var wholeFile: VaultPath? { type == "file" && subpath == nil ? vaultPath : nil }

    /// The symbol above a phone's files, where a file has the one its own row has.
    var fileListSymbol: String {
        wholeFile.map { path in DocumentKind(path: path).listSymbol(fileExtension: path.fileExtension) } ?? sidebarSystemImage
    }

    /// The symbol the sidebar lists the bookmark with.
    var sidebarSystemImage: String {
        switch type {
        case "file":
            if subpath?.contains("^") == true { return "square.dashed" }
            if subpath != nil { return "number" }
            return vaultPath.map { path in DocumentKind(path: path) == .pdf ? "doc.richtext" : "doc.text" } ?? "doc.text"
        case "folder": return "folder"
        case "search": return "magnifyingglass"
        case "url": return "globe"
        case "graph": return "point.3.connected.trianglepath.dotted"
        default: return "bookmark"
        }
    }
}
