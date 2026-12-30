/**
 * File: WorkspaceMentions.swift
 * -----------------------------
 * Layer: UI
 * Description: Linked and unlinked mentions of a note, turning a mention into a link, and the notes a link can be made to.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

/// One note that mentions another, with the lines where it does.
struct MentionGroup: Identifiable, Equatable {
    let path: VaultPath
    let matches: [SearchMatch]
    var id: VaultPath { path }
}

/// Obsidian's Backlinks panel: linked mentions with their lines, and unlinked mentions,
/// which can be turned into links.
extension WorkspaceModel {
    /// At most this many notes are read for either list, so a much-linked note stays quick.
    private static var maximumMentioningNotes: Int { 200 }

    /// The note's name and aliases, the words that can name it, read away from the main thread: the aliases come
    /// from parsing the whole note, which took 14 ms of the main thread in the simulator each time a long note opened
    /// while Backlinks was the panel chosen, shown or not (2026-12-03).
    nonisolated static func mentionNames(of note: VaultPath, text: String) async -> [String] {
        await Task.detached { names(of: note, inText: text) }.value
    }

    /// The note's name and aliases, read where this is called.
    nonisolated static func names(of note: VaultPath, inText text: String) -> [String] {
        let aliases = (try? MarkdownSemantics.parse(text).aliases) ?? []
        return [note.stem] + aliases.filter { alias in !alias.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// The notes that link to `note` in their text or properties, each with the lines of its links to it, as far as `maximumMentioningNotes` go;
    /// `linkingNoteCount` says how many there are.
    func linkedMentions(of note: VaultPath, names: [String]) async -> (groups: [MentionGroup], linkingNoteCount: Int) {
        guard let index else { return ([], 0) }
        // `try?`: an index that cannot answer lists no mentions.
        let linkingNotes = ((try? await index.backlinks(to: note, includesPropertyLinks: true)) ?? []).filter { source in source != note }
        let sources = linkingNotes.prefix(Self.maximumMentioningNotes)
        var groups: [MentionGroup] = []
        for source in sources {
            guard !Task.isCancelled else { break } // Another note is shown: whoever asked drops the list.
            guard let text = await currentText(of: source) else { continue }
            var matches: [SearchMatch] = []
            for candidate in await Self.linkCandidates(in: text, names: names) {
                guard await resolveLink(candidate.target, from: source, isWiki: candidate.isWiki) == note else { continue }
                matches.append(candidate.excerpt)
            }
            // A note whose links the index knows but the text no longer has (an unsaved
            // edit) is still listed, by name, until the index catches up.
            groups.append(MentionGroup(path: source, matches: matches))
        }
        return (groups, linkingNotes.count)
    }

    /// The links of `text` that may name a note by one of `names`, each with its line. A note's text is searched away from the main
    /// thread: the panel stands beside a note being read or written, and lists up to 200 notes after a change of any of them.
    @concurrent
    private nonisolated static func linkCandidates(in text: String, names: [String]) async -> [(target: String, isWiki: Bool, excerpt: SearchMatch)] {
        let links = (try? Mentions.linkCandidates(in: text, names: names)) ?? [] // A text that cannot be read shows no line.
        return links.map { link in (link.target, link.isWiki, SearchExcerpts.excerpt(around: link.range, in: text as NSString)) }
    }

    /// The lines of `text` that write one of `names` without linking it, found away from the main thread.
    @concurrent
    private nonisolated static func unlinkedMentions(of names: [String], in text: String) async -> [SearchMatch] {
        Mentions.unlinkedMentions(of: names, in: text).map { range in SearchExcerpts.excerpt(around: range, in: text as NSString) }
    }

    /// How many notes found by search are read for unlinked mentions, so a common name stays quick.
    static var maximumNotesReadForUnlinkedMentions: Int { 1_000 }

    /// Notes that write the note's name or an alias without linking it, as far as `maximumMentioningNotes`
    /// of them (or `maximumNotesReadForUnlinkedMentions` notes read) go: `isCut` says there are more.
    func unlinkedMentions(of note: VaultPath, names: [String]) async -> (groups: [MentionGroup], isCut: Bool) {
        guard let index else { return ([], false) }
        let query = names.map { name in "content:\"" + name.replacingOccurrences(of: "\"", with: " ") + "\"" }.joined(separator: " OR ")
        var groups: [MentionGroup] = []
        var notesRead = 0
        var continuation: SearchContinuation?
        repeat {
            // `try?`: a search that cannot run lists what was found so far.
            guard !Task.isCancelled, let page = try? await index.search(query, limit: Self.maximumMentioningNotes, after: continuation) else {
                return (groups, false)
            }
            for result in page.results where result.path != note && DocumentKind(path: result.path) == .markdown {
                guard groups.count < Self.maximumMentioningNotes, notesRead < Self.maximumNotesReadForUnlinkedMentions else { return (groups, true) }
                notesRead += 1
                guard !Task.isCancelled else { return (groups, false) }
                guard let text = await currentText(of: result.path) else { continue }
                let mentions = await Self.unlinkedMentions(of: names, in: text)
                guard !mentions.isEmpty else { continue }
                groups.append(MentionGroup(path: result.path, matches: mentions))
            }
            continuation = page.continuation
        } while continuation != nil
        return (groups, false)
    }

    /// Turns an unlinked mention into a link to `note`, as Obsidian's "Link" button does,
    /// and returns whether the link was written; a failure is reported in `errorMessage`.
    /// The note it is in changes through its editor when open, so the change can be undone;
    /// otherwise the file is rewritten only if it is still as it was read.
    func linkMention(_ match: SearchMatch, in source: VaultPath, to note: VaultPath) async -> Bool {
        guard let store else { return false }
        let settings = vaultSettings
        let fileCount = (try? await index?.fileCount(named: note.name)) ?? 0
        var linkTarget = LinkCompletion.linkTarget(for: note, from: source, settings: settings, isNameUnique: fileCount <= 1)
        if settings.usesWikilinks { linkTarget = await targetAWikilinkCanHold(linkTarget, for: note, from: source) }
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~/")
        let linkedPath = LinkCompletion.withExtension(linkTarget, of: note)
        let destination = linkedPath.addingPercentEncoding(withAllowedCharacters: unreserved) ?? linkedPath
        let range = NSRange(location: match.location, length: match.length)
        do {
            if let session = openNoteTakingChanges(at: source) {
                guard Self.mentionIsStill(at: range, in: session.text, matching: match) else { throw Self.mentionChanged }
                let edit = Mentions.linkingEdit(mention: range, in: session.text, linkTarget: linkTarget, usesWikilinks: settings.usesWikilinks,
                                                markdownDestination: destination)
                // The note may be open beside this one: its cursor and its page stay where they are.
                session.apply(edit.keepingSelection(session.selection))
                // An editor autosaves the edit like typing; a tab out of sight has none.
                try await saveChange(in: session)
                return true
            }
            let snapshot = try await store.read(source, maximumBytes: MarkdownSession.maximumEditableBytes)
            // Read and written as a note is: a byte order mark is neither counted in the
            // mention's place nor dropped from the file.
            guard let decoded = NoteTextEncoding.decode(snapshot.data), Self.mentionIsStill(at: range, in: decoded.text, matching: match) else { throw Self.mentionChanged }
            let text = decoded.text
            let edit = Mentions.linkingEdit(mention: range, in: text, linkTarget: linkTarget, usesWikilinks: settings.usesWikilinks, markdownDestination: destination)
            let updated = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
            _ = try await store.save(NoteTextEncoding.encode(updated, hasByteOrderMark: decoded.hasByteOrderMark), at: source, expecting: .revision(snapshot.revision))
            await filesSavedOutsideEditors([source]).value
            return true
        } catch {
            errorMessage.report(error)
            return false
        }
    }

    private static var mentionChanged: GraphiteError {
        GraphiteError.unavailable("The note changed since the mentions were listed. Look again and try once more.")
    }

    /// Whether the words at `range` are still those the mention was found for.
    private static func mentionIsStill(at range: NSRange, in text: String, matching match: SearchMatch) -> Bool {
        let source = text as NSString
        guard NSMaxRange(range) <= source.length, let highlighted = match.highlightedRanges.first else { return false }
        let excerptWords = (match.excerpt as NSString).substring(with: NSRange(location: highlighted.lowerBound, length: highlighted.count))
        return source.substring(with: range) == excerptWords
    }

    /// A note's text: as open in a tab, with unsaved changes, else as saved.
    func currentText(of path: VaultPath) async -> String? {
        if let session = openNoteTakingChanges(at: path) { return session.text }
        guard let store, let snapshot = try? await store.read(path, maximumBytes: MarkdownSession.maximumEditableBytes) else { return nil }
        return NoteTextEncoding.decode(snapshot.data)?.text
    }
}

/// The notes the Link to Note sheet offers.
extension WorkspaceModel {
    /// The most notes listed by name before anything is typed.
    static let listedNoteCount = 200
    /// How many notes found by the words inside are enough, and how many pages of files that hold them are read for that many.
    private static let notesFoundInsideCount = 50
    private static let maximumSearchPageCount = 10

    /// The notes to offer for `query`: those of that name or alias, as the quick switcher finds them, then those that hold the
    /// words. Before anything is typed, the notes opened lately and then the vault's notes in path order. The index is asked for
    /// notes only, so other files never fill the list in their place.
    /// - Parameters:
    ///   - notePath: The note the link goes into, which is not offered; nil where a note is chosen for something else.
    ///   - listedNoteCount: How many of the vault's notes are listed before anything is typed.
    func notesToLink(matching query: String, from notePath: VaultPath?,
                     listedNoteCount: Int = WorkspaceModel.listedNoteCount) async throws -> [VaultPath] {
        guard let index else { return [] }
        let words = query.trimmingCharacters(in: .whitespaces)
        func isNote(_ path: VaultPath) -> Bool { DocumentKind(path: path) == .markdown }
        var found: [VaultPath]
        if words.isEmpty {
            found = existingRecentFiles(limit: RecentFiles.maximumCount, excluding: notePath.map { path in [path] } ?? [])
            for fileExtension in ["md", "markdown"] { found += try await index.paths(withFileExtension: fileExtension, limit: listedNoteCount) }
        } else {
            found = try await index.quickSwitcherMatches(for: words, onlyFileExtensions: ["md", "markdown"], alsoMatchesAliases: true).map(\.path)
            // Pictures and PDFs whose names hold the words can fill whole pages of the search.
            var page = try await index.search(words)
            var notes = page.results.map(\.path).filter(isNote)
            var pageCount = 1
            while notes.count < Self.notesFoundInsideCount, pageCount < Self.maximumSearchPageCount, let continuation = page.continuation {
                page = try await index.search(words, after: continuation)
                notes += page.results.map(\.path).filter(isNote)
                pageCount += 1
            }
            found += notes
        }
        var seenPaths: Set<VaultPath> = []
        return found.filter { path in isNote(path) && seenPaths.insert(path).inserted }
    }
}
