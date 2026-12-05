/**
 * File: PhoneNoteMenuLayout.swift
 * -------------------------------
 * Layer: UI
 * Description: What the phone's note menu (•••) lists and in which sections, so it fits one screen without scrolling and
 *              keeps every frequent action one tap away.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 05/12/2026
 */

import Foundation
import SwiftUI

/// One row of the phone's note menu. A row of buttons (`sharing`, `fileActions`) is one row, taller than a plain one.
enum PhoneNoteMenuEntry: Hashable, CaseIterable {
    /// Share, Copy Link and Bookmark, side by side.
    case sharing
    /// Format, Insert and Add Property (shown as "Property") side by side: the keyboard bar's menus again for a note being written.
    case writing
    /// View ›: Fold All, Unfold All and Graph, which a phone changes rarely.
    case view
    case readAloud
    /// Rename, Move and File › side by side; File › holds the file's rarer commands (Make a Copy, Export, Print, Present,
    /// File Recovery, Save Now, plugins).
    case fileActions
    case settings
    /// Delete, in red, alone at the end of the menu: a tile beside Move at Move's size and weight, it was one slip of the
    /// finger from it (persona review, 2026-12-04). Deleting is unchanged: it asks first only where Undo cannot bring the
    /// file back (`FileDeletionPolicy`).
    case delete

    /// The entry's height in plain rows: a row of buttons with titles under their symbols is about 1.8 (measured on an
    /// iPhone 17 Pro at the default text size).
    var heightInRows: Double {
        switch self {
        case .sharing, .writing, .fileActions: 1.8
        case .view, .readAloud, .settings, .delete: 1
        }
    }
}

/// A button of the menu's rows of three: the word under its symbol and the name VoiceOver reads. A third of the menu's
/// width holds one word of about eight letters: "Add Property" broke over two lines there as "Add Proper-ty" (the
/// iPhone review of 2026-12-02). From XXL up, where "Bookmark" broke as "Book-mark", the menu lists the three as rows
/// of their own (`fitsRowOfThree`), where the whole name fits and a lone "Property" would not say what it does.
struct PhoneNoteMenuRowTitle: Equatable {
    let shown: String
    let spoken: String

    static let addProperty = PhoneNoteMenuRowTitle(shown: "Property", spoken: "Add Property")
    static let bookmark = PhoneNoteMenuRowTitle(shown: "Bookmark", spoken: "Bookmark")
    /// For a bookmarked note, whose symbol is filled.
    static let removeBookmark = PhoneNoteMenuRowTitle(shown: "Bookmark", spoken: "Remove Bookmark")

    func title(isInRowOfThree: Bool) -> String { isInRowOfThree ? shown : spoken }

    /// Whether every title of the rows of three (Share, Copy Link, Bookmark, Format, Insert, Property, Rename,
    /// Move, Delete) fits a third of the menu without breaking a word, at this text size: up to XL, checked on an
    /// iPhone 17 Pro.
    static func fitsRowOfThree(at size: DynamicTypeSize) -> Bool { size < .xxLarge }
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
        var file: [PhoneNoteMenuEntry] = [.fileActions]
        if offer.offersSettings { file.append(.settings) }
        return [[.sharing], writing, file, [.delete]]
    }

    /// The height the menu takes on screen, in plain rows, the gaps between sections included.
    static func heightInRows(of sections: [[PhoneNoteMenuEntry]]) -> Double {
        let entries = sections.joined().reduce(0) { height, entry in height + entry.heightInRows }
        return entries + Double(max(sections.count - 1, 0)) * sectionGapInRows
    }
}
