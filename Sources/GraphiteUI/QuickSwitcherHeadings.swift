/**
 * File: QuickSwitcherHeadings.swift
 * ---------------------------------
 * Layer: UI
 * Description: The headings the iPhone's quick switcher lists under the notes it found, for the words typed, so a heading is
 *              reached without typing "#".
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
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
