/**
 * File: QuickSwitcherHeadings.swift
 * ---------------------------------
 * Layer: UI
 * Description: The headings the iPhone's quick switcher lists under the notes it found, for the words typed, so a heading is
 *              reached without typing "#".
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

/// Which of the headings found are listed.
enum QuickSwitcherHeadingRows {
    /// The most headings listed under the notes, so they never crowd the notes out.
    static let maximumCount = 5
    /// The most headings listed from one note.
    static let maximumPerNote = 2
    static let sectionTitle = "Headings"

    /// The headings found for an earlier query that still hold every word of `query`, their matched characters found again:
    /// shown with the files of the new query until its own headings arrive, so the panel changes its height once, and no
    /// heading stays listed that the field no longer names.
    static func stillMatching(_ headings: [QuickSwitcherHeadingMatch], query: String) -> [QuickSwitcherHeadingMatch] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        let words = trimmedQuery.split(separator: " ").map { word in VaultNameMatching.folded(String(word)) }
        guard trimmedQuery.count >= 2 else { return [] }
        return headings.filter { heading in
            let text = VaultNameMatching.folded(heading.heading)
            return words.allSatisfy { word in text.contains(word) }
        }.map { heading in
            QuickSwitcherHeadingMatch(path: heading.path, heading: heading.heading, score: heading.score,
                                      matchedRanges: FuzzyMatcher.match(trimmedQuery, in: heading.heading)?.matchedRanges ?? [])
        }
    }

    /// The headings to list, in the order given, without a heading that only repeats the name of its note (the note itself is
    /// listed), with one row for a heading a note holds twice (rows need distinct identifiers) and at most `maximumPerNote` of one note.
    static func selected(from headings: [QuickSwitcherHeadingMatch]) -> [QuickSwitcherHeadingMatch] {
        var perNoteCount: [VaultPath: Int] = [:]
        var seenIdentifiers: Set<String> = []
        var selected: [QuickSwitcherHeadingMatch] = []
        for heading in headings where selected.count < maximumCount {
            guard seenIdentifiers.insert(heading.id).inserted else { continue }
            let repeatsNoteName = heading.heading.caseInsensitiveCompare(heading.path.stem) == .orderedSame
            guard !repeatsNoteName, perNoteCount[heading.path, default: 0] < maximumPerNote else { continue }
            perNoteCount[heading.path, default: 0] += 1
            selected.append(heading)
        }
        return selected
    }
}

extension QuickSwitcher {
    /// The headings that hold the words of `switcher`, for the phone's list: none while the field already names a place in a
    /// note (`Note#Heading`) or a folder, which are looked up as typed.
    func headings(matching switcher: SwitcherQuery) async -> [QuickSwitcherHeadingMatch] {
        guard phone != nil, switcher.fragment == nil, !switcher.noteQuery.contains("/") else { return [] }
        return (try? await workspace.index?.quickSwitcherHeadings(for: switcher.noteQuery)) ?? [] // A failed lookup lists no headings.
    }

    /// The rows for the headings found for the field's text, each opening its note at the heading.
    func headingItems(switcher: SwitcherQuery) -> [PaletteItem] {
        guard phone != nil, switcher.fragment == nil else { return [] }
        return QuickSwitcherHeadingRows.selected(from: headingMatches).map { match in
            let folder = match.path.parent.rawValue
            let noteName = workspace.preferences.displayName(for: match.path)
            var item = PaletteItem(id: "heading|" + match.id, title: match.heading, titleHighlights: match.matchedRanges,
                                   subtitle: folder.isEmpty ? noteName : noteName + " — " + folder, systemImage: "number") { [workspace] in
                Task { await workspace.follow(WikiLinkResolver.markdownTarget(for: match.path, fragment: match.heading), from: match.path, isWiki: false) }
            }
            item.sectionTitle = QuickSwitcherHeadingRows.sectionTitle
            return item
        }
    }
}
