/**
 * File: QuickFindStartRows.swift
 * ------------------------------
 * Layer: UI
 * Description: What the iPhone's find field means and shows: before anything is typed (Today's Note, New from Template,
 *              pinned and recent notes) and after a ">" (the command palette).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

/// The find field's text read as the iPhone reads it: a first ">" turns the field into the command palette, so the phone
/// needs no ⌘ button, and deleting the ">" goes back to finding notes.
enum FindFieldMode: Equatable {
    /// Finding notes by the field's text, as typed.
    case notes(String)
    /// The command palette, filtered by the words after the ">".
    case commands(String)

    static let commandPrefix: Character = ">"

    /// - Parameter acceptsCommands: False where the field is only for notes (the iPad and the Mac, which have a command
    ///   palette of their own).
    init(fieldText: String, acceptsCommands: Bool) {
        if acceptsCommands, fieldText.first == Self.commandPrefix {
            self = .commands(String(fieldText.dropFirst()).trimmingCharacters(in: .whitespaces))
        } else {
            self = .notes(fieldText)
        }
    }

    var isCommands: Bool {
        if case .commands = self { return true }
        return false
    }
}

/// The two groups of rows the find field lists before anything is typed.
enum QuickFindStartGroup: Equatable {
    case quick, pinnedAndRecent

    var title: String {
        switch self {
        case .quick: "Quick"
        case .pinnedAndRecent: "Pinned and Recent"
        }
    }
}

/// A row of the find field before anything is typed.
enum QuickFindStartRow: Equatable, Identifiable {
    case todaysNote
    case newFromTemplate
    case pinned(VaultPath)
    case recent(VaultPath)

    var id: String {
        switch self {
        case .todaysNote: "start-todays-note"
        case .newFromTemplate: "start-new-from-template"
        case .pinned(let path): "start-pinned|" + path.rawValue
        case .recent(let path): "start-recent|" + path.rawValue
        }
    }

    var group: QuickFindStartGroup {
        switch self {
        case .todaysNote, .newFromTemplate: .quick
        case .pinned, .recent: .pinnedAndRecent
        }
    }
}

/// The rows the find field lists before anything is typed, in order: the quick actions the vault offers, then the notes
/// pinned as bookmarks, then the notes opened last.
struct QuickFindStartRows: Equatable {
    /// The notes listed under Pinned and Recent, so the list stays about one screen tall.
    static let maximumNoteCount = 8
    /// Pinned notes take at most this many of them, so the notes opened last always show too.
    static let maximumPinnedCount = 4

    let rows: [QuickFindStartRow]

    /// - Parameters:
    ///   - offersTodaysNote: False while the Daily notes core plugin is off.
    ///   - offersNewFromTemplate: False without a Templates folder or without templates in it.
    ///   - pinnedPaths: The notes bookmarked, in the bookmarks' order.
    ///   - recentPaths: The notes opened last, newest first.
    init(offersTodaysNote: Bool, offersNewFromTemplate: Bool, pinnedPaths: [VaultPath], recentPaths: [VaultPath]) {
        var rows: [QuickFindStartRow] = []
        if offersTodaysNote { rows.append(.todaysNote) }
        if offersNewFromTemplate { rows.append(.newFromTemplate) }
        var listedPaths: Set<VaultPath> = []
        var noteRows: [QuickFindStartRow] = []
        for path in pinnedPaths where noteRows.count < Self.maximumPinnedCount && listedPaths.insert(path).inserted {
            noteRows.append(.pinned(path))
        }
        for path in recentPaths where noteRows.count < Self.maximumNoteCount && listedPaths.insert(path).inserted {
            noteRows.append(.recent(path))
        }
        self.rows = rows + noteRows
    }
}

/// The titles of the sections a list of palette rows falls into.
enum PaletteSections {
    /// The heading to draw above a row: its section's title where the section starts at that row (the row above has another
    /// title or none), else nil.
    static func title(of current: String?, after previous: String?) -> String? {
        current == previous ? nil : current
    }

    /// The heading to draw above each row of a list, given the rows' section titles in the list's order. Drawn from the first
    /// row down, a section's heading is above its first row; drawn from the last row up (`isReversed`, the phone's list, whose
    /// best match is nearest the field at the bottom), above its last, which is the first one drawn.
    static func headings(for titles: [String?], isReversed: Bool) -> [String?] {
        titles.indices.map { index in
            let neighbourIndex = isReversed ? index + 1 : index - 1
            let neighbourTitle = titles.indices.contains(neighbourIndex) ? titles[neighbourIndex] : nil
            return title(of: titles[index], after: neighbourTitle)
        }
    }
}
