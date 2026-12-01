/**
 * File: PhoneNoteMenuLayout.swift
 * -------------------------------
 * Layer: UI
 * Description: What the phone's note menu (•••) lists and in which sections, so it fits one screen without scrolling and
 *              keeps every frequent action one tap away.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation

/// One row of the phone's note menu. A row of buttons (`sharing`, `fileActions`) is one row, taller than a plain one.
enum PhoneNoteMenuEntry: Hashable, CaseIterable {
    /// Share, Copy Link and Bookmark, side by side.
    case sharing
    /// Format, Insert and Emoji side by side: the keyboard bar's menus again for a note being written, and the note's emoji.
    case writing
    /// View ›: Page Width (Narrow or Wide), Fold All, Unfold All and Graph, which a phone changes rarely.
    case view
    case readAloud
    /// Rename, Move and Delete, side by side.
    case fileActions
    /// File ›: the file's rarer commands (Make a Copy, Export, Print, Present, File Recovery, Save Now, plugins).
    case fileCommands
    case settings

    /// The entry's height in plain rows: a row of buttons with titles under their symbols is about 1.8 (measured on an
    /// iPhone 17 Pro at the default text size).
    var heightInRows: Double {
        switch self {
        case .sharing, .writing, .fileActions: 1.8
        case .view, .readAloud, .fileCommands, .settings: 1
        }
    }
}

/// What the phone's note menu can offer, from the core plugins that are on.
struct PhoneNoteMenuOffer: Equatable {
    var offersReadAloud: Bool
    /// Add Property, beside Format and Insert (the Properties core plugin).
    var offersNoteAdditions: Bool
    var offersSettings: Bool
}

extension WorkspaceModel {
    /// What the phone's note menu offers now; the menu adds Settings when the window can open it from a note.
    var phoneNoteMenuOffer: PhoneNoteMenuOffer {
        PhoneNoteMenuOffer(offersReadAloud: readAloud != nil, offersNoteAdditions: preferences.isEnabled(.properties), offersSettings: false)
    }
}

/// The phone's note menu, by sections. Apple's guidelines keep submenus to one level and frequent actions one tap away:
/// the menu's own entries are actions or one submenu each, and everything a person does weekly (format, insert, share,
/// bookmark, rename, delete, Settings) is on the first screen of the menu. The menu ran to two screens on a phone,
/// with Format › Color › and Format › Paragraph › two levels deep (HUNT-277, the iPhone review of 2026-12-01).
enum PhoneNoteMenuLayout {
    /// The height, in plain rows, a phone shows before the menu scrolls: an iPhone 17 Pro at the default text size shows
    /// about 11.7 rows of the menu opened from the navigation bar (about 39 points a row, the menu's padding included).
    static let rowsShownWithoutScrolling = 11.7
    /// The gap between two sections, in plain rows.
    static let sectionGapInRows = 0.25

    static func sections(for offer: PhoneNoteMenuOffer) -> [[PhoneNoteMenuEntry]] {
        var writing: [PhoneNoteMenuEntry] = [.writing, .view]
        if offer.offersReadAloud { writing.append(.readAloud) }
        var file: [PhoneNoteMenuEntry] = [.fileActions, .fileCommands]
        if offer.offersSettings { file.append(.settings) }
        return [[.sharing], writing, file]
    }

    /// The height the menu takes on screen, in plain rows, the gaps between sections included.
    static func heightInRows(of sections: [[PhoneNoteMenuEntry]]) -> Double {
        let entries = sections.joined().reduce(0) { height, entry in height + entry.heightInRows }
        return entries + Double(max(sections.count - 1, 0)) * sectionGapInRows
    }
}
