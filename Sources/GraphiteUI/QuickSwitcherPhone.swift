/**
 * File: QuickSwitcherPhone.swift
 * ------------------------------
 * Layer: UI
 * Description: The quick switcher on the iPhone: before anything is typed it lists Today's Note, New from Template and the
 *              pinned and recent notes, and a first ">" in its field turns it into the command palette.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the iPhone's find field needs beyond finding notes. Nil on the iPad and the Mac, whose quick switcher is only for notes.
struct QuickSwitcherPhone {
    /// The commands behind ">".
    let commands: [PaletteCommand]
    let recentCommandIdentifiers: Binding<[String]>
    /// Opens the list of templates, whose choice makes a new note.
    let showNewNoteFromTemplate: () -> Void
    /// What is in front, which orders the commands behind ">" before anything follows it.
    var commandContext: PaletteCommandContext = .document

    static let prompt = "Find, or > for commands"
    static let searchInsideNotesIdentifier = "search-inside-notes"
}

extension QuickSwitcher {
    /// The rows before anything is typed: the quick actions the vault offers, then the pinned and recent notes.
    func phoneStartItems(_ phone: QuickSwitcherPhone) -> [PaletteItem] {
        let preferences = workspace.preferences
        let currentPath = workspace.selection
        let recentPaths = workspace.existingRecentFiles(limit: 20, excluding: Set([currentPath].compactMap { path in path }))
        let start = QuickFindStartRows(offersTodaysNote: preferences.isEnabled(.dailyNotes), offersNewFromTemplate: hasTemplates,
                                       pinnedPaths: pinnedPaths(), recentPaths: recentPaths)
        return start.rows.map { row in startItem(for: row, phone: phone) }
    }

    /// The notes bookmarked, in the bookmarks' order and without a place in the note: bookmarks of headings and blocks are
    /// reached from the Bookmarks list.
    private func pinnedPaths() -> [VaultPath] {
        guard workspace.preferences.isEnabled(.bookmarks) else { return [] }
        return workspace.bookmarks.allBookmarks.compactMap { bookmark in
            guard bookmark.type == "file", bookmark.subpath == nil, let path = bookmark.vaultPath, workspace.isInVault(path) else { return nil }
            return path
        }
    }

    private func startItem(for row: QuickFindStartRow, phone: QuickSwitcherPhone) -> PaletteItem {
        var item: PaletteItem
        switch row {
        case .todaysNote:
            item = PaletteItem(id: row.id, title: "Today’s Note", systemImage: "calendar") { [workspace] in
                Task { await workspace.openDailyNote() }
            }
        case .newFromTemplate:
            item = PaletteItem(id: row.id, title: "New from Template", systemImage: "doc.badge.plus", run: phone.showNewNoteFromTemplate)
        case .pinned(let path):
            item = noteStartItem(path, systemImage: "pin")
        case .recent(let path):
            item = noteStartItem(path, systemImage: "clock")
        }
        item.sectionTitle = row.group.title
        return item
    }

    private func noteStartItem(_ path: VaultPath, systemImage: String) -> PaletteItem {
        fileItem(path, title: workspace.preferences.displayName(for: path), highlights: [], alias: nil, switcher: SwitcherQuery(""), systemImage: systemImage)
    }
}

extension QuickSwitcher {
    /// The last row of a typed list: searches the text of the notes for the field's words, which the list above does not (it
    /// matches names). It opens the file list's search with them, as Search Inside Notes does.
    func searchInsideNotesItem(for fieldText: String) -> PaletteItem {
        let words = fieldText.trimmingCharacters(in: .whitespaces)
        return PaletteItem(id: QuickSwitcherPhone.searchInsideNotesIdentifier, title: "Search inside notes for “\(words)”",
                           systemImage: "text.magnifyingglass") { [workspace] in
            workspace.sidebarSearch.query = words
            workspace.searchFocusRequest += 1
        }
    }
}
