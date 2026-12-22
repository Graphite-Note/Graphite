/**
 * File: QuickSwitcher.swift
 * -------------------------
 * Layer: UI
 * Description: The quick switcher: opens any file by a few letters of its name, alias or path, or creates a note; on the iPhone
 *              it also lists the headings and the commands behind ">" and ends a typed list with a search inside the notes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteIndex

/// Opens any file by a few letters of its name, alias or path, or creates a note, as
/// Obsidian's quick switcher does. Empty, it lists recent files.
struct QuickSwitcher: View {
    @Bindable var workspace: WorkspaceModel
    /// The iPhone's extras (`QuickSwitcherPhone`); nil on the iPad and the Mac.
    var phone: QuickSwitcherPhone?
    let close: () -> Void
    @Environment(\.noteIcons) private var noteIcons
    @State private var query = ""
    /// Whether the Templates core plugin is on and its folder has notes, read when the switcher opens.
    @State var hasTemplates = false
    @State private var matches: [QuickSwitcherMatch] = []
    /// The headings of notes that hold the query's words, listed under the notes on the phone.
    @State var headingMatches: [QuickSwitcherHeadingMatch] = []
    /// The query `matches` were found for.
    @State private var matchedQuery = ""
    @State private var typingPause = TypedQueryPause(.milliseconds(60))

    var body: some View {
        QuickPalette(prompt: phone == nil ? "Find or create a note…" : QuickSwitcherPhone.prompt, query: $query, items: items,
                     emptyMessage: emptyMessage,
                     isUpdating: !fieldMode.isCommands && matchedQuery != query, otherSideTitle: workspace.otherSideTitleIfOffered,
                     fitsItsRows: phone != nil && query.isEmpty, close: close)
            .task {
                // Only the phone's start rows offer New from Template, so only the phone lists the templates folder.
                guard phone != nil else { return }
                hasTemplates = workspace.preferences.isEnabled(.templates) && !workspace.templateFiles().isEmpty
            }
            .task(id: query) {
                guard !fieldMode.isCommands else { return } // Commands are listed at once, with no lookup.
                let delay = typingPause.delayAfterChange(at: workspace.clock.now)
                do { try await workspace.clock.sleep(for: delay) } catch { return } // A newer query replaced this one.
                let searchedQuery = query
                let noteQuery = SwitcherQuery(searchedQuery).noteQuery
                let index = workspace.index
                // Both are looked up at once.
                async let noteLookup = index?.quickSwitcherMatches(for: noteQuery)
                async let headingLookup = headings(matching: SwitcherQuery(searchedQuery))
                let foundMatches = try? await noteLookup // A failed lookup lists nothing.
                // A lookup cancelled because the query changed found nothing; storing that
                // would flash "No files match." for the old query.
                guard !Task.isCancelled else { return }
                matches = foundMatches ?? []
                matchedQuery = searchedQuery
                // The phone lists the headings that hold the words too, so none needs a "#" typed. They follow the files:
                // every heading of the vault is compared, which takes a while in a large one.
                let foundHeadings = await headingLookup
                guard !Task.isCancelled else { return }
                headingMatches = foundHeadings
            }
    }

    private var fieldMode: FindFieldMode { FindFieldMode(fieldText: query, acceptsCommands: phone != nil) }

    private var emptyMessage: String {
        if fieldMode.isCommands { return "No commands match." }
        return query.isEmpty ? "Files you open appear here." : "No files match."
    }

    private var items: [PaletteItem] {
        if case .commands(let filter) = fieldMode, let phone {
            return CommandPaletteItems.items(for: phone.commands, matching: filter, recentCommandIdentifiers: phone.recentCommandIdentifiers,
                                             frecency: workspace.commandFrecency, now: .now, context: phone.commandContext,
                                             didRun: workspace.recordCommandUse)
        }
        let switcher = SwitcherQuery(query)
        if switcher.noteQuery.isEmpty {
            if let phone { return phoneStartItems(phone) }
            return workspace.existingRecentFiles(limit: 20, excluding: Set([workspace.selection].compactMap { path in path })).map { path in
                fileItem(path, title: workspace.preferences.displayName(for: path), highlights: [], alias: nil, switcher: switcher)
            }
        }
        // Recent files rank a little higher, as Obsidian ranks them, and files opened often and lately higher still.
        let recentPaths = Set(workspace.recentFiles.paths.prefix(10))
        let rankedMatches = PaletteRanking.rankedFileMatches(Self.uniqueMatches(matches), path: \.path, tier: \.tier, score: \.score,
                                                             recentPaths: recentPaths, frecency: workspace.fileFrecency, at: .now)
        var ranked = rankedMatches.map { match in
            fileItem(match.path, title: Self.title(of: match, foundFor: matchedQuery), highlights: match.matchedRanges, alias: match.alias, switcher: switcher)
        }
        if phone != nil { ranked += headingItems(switcher: switcher) }
        let typedPath = switcher.noteQuery.hasPrefix("/") ? String(switcher.noteQuery.dropFirst()) : switcher.noteQuery
        let isExistingNote = matches.contains { match in
            guard match.alias == nil else { return false }
            let isNameOnly = switcher.folder == nil && !typedPath.contains("/")
            let existingText = isNameOnly ? VaultIndex.switcherName(match.path) : VaultIndex.switcherPathText(match.path.rawValue)
            return existingText.caseInsensitiveCompare(typedPath) == .orderedSame
        }
        if !isExistingNote { ranked.append(creationItem(for: switcher)) }
        if phone != nil { ranked.append(searchInsideNotesItem(for: query)) }
        return ranked
    }

    /// The text a match is listed under. It follows the query the match was found for, not
    /// the one being typed, since the match's highlighted ranges are offsets into that text.
    static func title(of match: QuickSwitcherMatch, foundFor matchedQuery: String) -> String {
        if let alias = match.alias { return alias }
        return SwitcherQuery(matchedQuery).noteQuery.contains("/") ? match.path.rawValue : VaultIndex.switcherName(match.path)
    }

    /// The matches without repeats, since each row's identifier must be unique. A note can
    /// list the same alias twice in its properties.
    static func uniqueMatches(_ matches: [QuickSwitcherMatch]) -> [QuickSwitcherMatch] {
        var seenIdentifiers: Set<String> = []
        return matches.filter { match in seenIdentifiers.insert(match.id).inserted }
    }

    /// - Parameter systemImage: The symbol drawn in place of the file's own icon, such as a pin for a pinned note.
    func fileItem(_ path: VaultPath, title: String, highlights: [Range<Int>], alias: String?, switcher: SwitcherQuery,
                  systemImage: String? = nil) -> PaletteItem {
        let folder = path.parent.rawValue
        let subtitle = alias != nil ? workspace.preferences.displayName(for: path) + (folder.isEmpty ? "" : " — " + folder) : (folder.isEmpty ? nil : folder)
        var item = PaletteItem(id: path.rawValue + "|" + (alias ?? ""), title: title, titleHighlights: highlights, subtitle: subtitle,
                               systemImage: systemImage ?? (alias != nil ? "arrow.turn.down.right" : DocumentKind(path: path).systemImage)) { [workspace] in
            // `Note#Heading` goes to the heading, `Note#^block` to the block.
            if let target = switcher.linkTarget(to: path) {
                Task { await workspace.follow(target, from: path, isWiki: true); workspace.returnKeyboardToActiveNote() }
            } else {
                Task { await workspace.open(path); workspace.returnKeyboardToActiveNote() }
            }
        }
        if alias == nil, systemImage == nil { item.noteIcon = noteIcons?.icon(of: path) }
        item.openElsewhere = { [workspace] placement in
            if let target = switcher.linkTarget(to: path) {
                Task { await workspace.follow(target, from: path, isWiki: true, placement: placement); workspace.returnKeyboardToActiveNote() }
            } else {
                Task { await workspace.open(path, placement: placement); workspace.returnKeyboardToActiveNote() }
            }
        }
        return item
    }
}

extension DocumentKind {
    var systemImage: String {
        switch self {
        case .markdown: "doc.text"
        case .pdf: "doc.richtext"
        case .image: "photo"
        case .media: "play.rectangle"
        case .base: "tablecells"
        case .canvas: "rectangle.3.group"
        case .other: "doc"
        }
    }
}
