/**
 * File: QuickSwitcher.swift
 * -------------------------
 * Layer: UI
 * Description: The quick switcher: opens any file by a few letters of its name, alias or path, or creates a note; on the iPhone
 *              it also lists the headings and the commands behind ">" and ends a typed list with a search inside the notes.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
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
                // Both are looked up at once.
                async let noteLookup = files(matching: SwitcherQuery(searchedQuery))
                async let headingLookup = headings(matching: SwitcherQuery(searchedQuery))
                let foundMatches = await noteLookup
                // A lookup cancelled because the query changed found nothing; storing that
                // would flash "No files match." for the old query.
                guard !Task.isCancelled else { return }
                matches = foundMatches
                matchedQuery = searchedQuery
                headingMatches = QuickSwitcherHeadingRows.stillMatching(headingMatches, query: SwitcherQuery(searchedQuery).noteQuery)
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
        // Files whose own name holds the “#” or “^” typed come before the notes a place is looked for in.
        let namedWhole = rankedMatches.filter { match in switcher.isNamedWhole(match) }
        let namedInPart = rankedMatches.filter { match in !switcher.isNamedWhole(match) }
        var ranked = (namedWhole + namedInPart).map { match in
            fileItem(match.path, title: Self.title(of: match, foundFor: matchedQuery), highlights: match.matchedRanges, alias: match.alias, switcher: switcher)
        }
        if phone != nil { ranked += headingItems(switcher: switcher) }
        let isExistingNote = matches.contains { match in
            guard match.alias == nil else { return false }
            let writtenName = switcher.reading(for: match.path, alias: nil).nameText
            // "Plan.md" names the note Plan, as the note it would create.
            let nameText = DocumentKind(path: match.path) == .markdown ? RenamedFileName.withoutTypedExtension(writtenName, fileExtension: "md") : writtenName
            let typedPath = nameText.hasPrefix("/") ? String(nameText.dropFirst()) : nameText
            let existingText = typedPath.contains("/") ? VaultIndex.switcherPathText(match.path.rawValue) : VaultIndex.switcherName(match.path)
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
        let nameText = SwitcherQuery(matchedQuery).reading(for: match.path, alias: nil).nameText
        return nameText.contains("/") ? match.path.rawValue : VaultIndex.switcherName(match.path)
    }

    /// The files `switcher` names, by each way to read it, the longest name first: `C# notes` finds the note of that name,
    /// and the notes that hold a C, where `notes` would be a heading. A failed lookup lists nothing.
    func files(matching switcher: SwitcherQuery) async -> [QuickSwitcherMatch] {
        var found: [QuickSwitcherMatch] = []
        for reading in switcher.readings {
            found += (try? await workspace.index?.quickSwitcherMatches(for: reading.nameText)) ?? [] // A failed lookup lists nothing.
        }
        return Self.uniqueMatches(found)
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
            if let target = switcher.linkTarget(to: path, alias: alias) {
                Task { await workspace.returnKeyboardToActiveNote { await workspace.follow(target, from: path, isWiki: false) } }
            } else {
                Task { await workspace.returnKeyboardToActiveNote { await workspace.open(path) } }
            }
        }
        if alias == nil, systemImage == nil { item.noteIcon = noteIcons?.icon(of: path) }
        item.openElsewhere = { [workspace] placement in
            if let target = switcher.linkTarget(to: path, alias: alias) {
                Task { await workspace.returnKeyboardToActiveNote { await workspace.follow(target, from: path, isWiki: false, placement: placement) } }
            } else {
                Task { await workspace.returnKeyboardToActiveNote { await workspace.open(path, placement: placement) } }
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

/// The field read for the files found by it.
extension SwitcherQuery {
    /// How the field is read for a file found by it: the longest text that finds the file, or the alias it is listed under.
    /// The “#” of `C# notes` belongs to the name of the note `C# notes`, and goes to a heading in the note `C`.
    func reading(for path: VaultPath, alias: String?) -> Reading {
        let shortestName = Reading(nameText: noteQuery, place: fragment)
        guard readings.count > 1 else { return shortestName }
        return readings.first { reading in Self.finds(path, alias: alias, by: reading.nameText) } ?? shortestName
    }

    /// Whether `nameText` finds the file, as the index looks it up: a text with a “/” in the path, any other in the name, or, when
    /// it has several words, each word in one piece in the path. A folder's name alone (`C#`) does not make a “#” typed after
    /// another note's name a part of the name.
    private static func finds(_ path: VaultPath, alias: String?, by nameText: String) -> Bool {
        if let alias { return FuzzyMatcher.match(nameText, in: alias) != nil }
        let pathText = VaultIndex.switcherPathText(path.rawValue)
        if nameText.contains("/") { return FuzzyMatcher.match(nameText, in: pathText) != nil }
        if FuzzyMatcher.match(nameText, in: VaultIndex.switcherName(path)) != nil { return true }
        let wordCount = nameText.split(whereSeparator: \.isWhitespace).count
        guard wordCount > 1, let match = FuzzyMatcher.match(nameText, in: pathText) else { return false }
        return match.matchedRanges.count <= wordCount
    }

    /// Whether the file is found by the whole field, with every “#” and “^” in its name or its folders.
    func isNamedWhole(_ match: QuickSwitcherMatch) -> Bool {
        readings.count == 1 || reading(for: match.path, alias: match.alias) == readings[0]
    }

    /// The target a match is followed to for the place in the note, written as a Markdown link is, so that a “#” or a “%” of the
    /// path stays a part of the path; nil when the field names only the file.
    func linkTarget(to path: VaultPath, alias: String? = nil) -> String? {
        reading(for: path, alias: alias).place.map { place in WikiLinkResolver.markdownTarget(for: path, fragment: place) }
    }
}
