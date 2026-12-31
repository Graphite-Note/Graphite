/**
 * File: NoteAdditions.swift
 * -------------------------
 * Layer: UI
 * Description: What adding to a note's page does on the phone and the iPad: its icon, its cover and its other
 *              properties, which the phone's Add Property sheet offers as kinds like any other, which devices draw the
 *              cover and the icon above the title in Live Preview, and when the phone's one quiet Add Property under a new
 *              note's title shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// Where a cover picture is chosen from: the photo library, Files, or a picture already in the vault.
enum NoteCoverSource: CaseIterable, Identifiable, Hashable {
    case photos, files, vault

    var id: Self { self }

    var title: String {
        switch self {
        case .photos: "Photos"
        case .files: "Files"
        case .vault: "From Vault"
        }
    }

    /// The title where nothing around it says that a cover is chosen, as in the `/` list.
    var titleNamingTheCover: String {
        switch self {
        case .photos: "Banner from Photos"
        case .files: "Banner from Files"
        case .vault: "Banner from Vault"
        }
    }

    var systemImage: String {
        switch self {
        case .photos: "photo.on.rectangle"
        case .files: "folder"
        case .vault: "tray.full"
        }
    }
}

/// What Add Property under a note's title, the Add Property sheet's Icon and Cover, and the icon's and the cover's own
/// menus do.
struct NoteAdditionActions {
    /// Opens the icon picker, whose Emoji button takes any emoji.
    let addEmoji: () -> Void
    /// Opens the picker of `source`; the picture chosen becomes the note's `banner`.
    let addCover: (NoteCoverSource) -> Void
    /// Removes the note's `banner` and the cover's position.
    let removeCover: () -> Void
    /// Starts a new property with the keyboard on its name: in the Properties panel in Live Preview, as a line of
    /// YAML in Source mode.
    let addDetails: () -> Void
    /// Removes the note's icon.
    var removeIcon: () -> Void = {}
    /// Opens the picker of `source`; the picture chosen becomes the note's icon (`icon: "[[picture]]"`).
    var chooseIconPicture: (NoteCoverSource) -> Void = { _ in }
    /// Places the cover's picture: 0 shows its top, 1 its bottom.
    var setCoverPosition: (Double) -> Void = { _ in }
    /// Finds the picture a cover or a picture icon names, from the note's folder as an embed is found.
    var findPicture: (NoteBanner.Source) async -> ReadingCover.Picture? = { _ in nil }
}

extension NoteAdditionActions {
    /// Whether a device shows the quiet Add Property under a new note's title (`NoteTitleAddProperty`) and drags a
    /// property's row instead of opening Edit Source on a long press of the Properties panel: the phone only. The iPad's
    /// panel keeps its own Add Property field and its long press.
    static func offersPhonePropertyEditing(on device: SettingsDevice) -> Bool {
        device == .phone
    }
}

/// What a picture chosen in the cover pickers becomes.
enum NotePicturePurpose: Hashable {
    case cover, icon
}

/// When the quiet Add Property under a note's title shows.
enum NoteTitleAddPropertyOffer {
    /// Whether the note offers Add Property under its title now: it has no frontmatter, so no Properties panel with its own
    /// Add Property, and it is new (no text) or the keyboard is up with the cursor at its very start, where a tap on the
    /// title puts it. Not for a cursor above or before the photos a note starts with: the row pushed the photos down from under
    /// the finger.
    static func isOffered(noteText: String, selection: NSRange, isTyping: Bool, isBesidePictures: Bool = false) -> Bool {
        let source = noteText as NSString
        guard FrontmatterLocator.length(in: source) == 0 else { return false }
        // Looked for in place, without copying the note's text, as this runs while the note is typed in.
        let firstVisibleCharacter = source.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted)
        if firstVisibleCharacter.location == NSNotFound { return true }
        return isTyping && !isBesidePictures && selection.length == 0 && selection.location == 0
    }

    /// Whether the note has a frontmatter, whose Properties panel offers Add Property itself.
    static func hasFrontmatter(_ noteText: String) -> Bool {
        FrontmatterLocator.length(in: noteText as NSString) > 0
    }
}
