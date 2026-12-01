/**
 * File: NoteAdditions.swift
 * -------------------------
 * Layer: UI
 * Description: What a note on the phone offers to add near its title, as Notion offers above a page's title: an
 *              emoji, a cover and details (properties), each only while the note has none, and the actions that add
 *              them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

/// One thing a note can be given from the row under its title.
enum NoteAddition: CaseIterable, Hashable {
    case emoji, cover, details

    var title: String {
        switch self {
        case .emoji: "Add Emoji"
        case .cover: "Add Cover"
        case .details: "Add Details"
        }
    }

    var systemImage: String {
        switch self {
        case .emoji: "face.smiling"
        case .cover: "photo"
        case .details: "list.bullet.rectangle"
        }
    }
}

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

    var systemImage: String {
        switch self {
        case .photos: "photo.on.rectangle"
        case .files: "folder"
        case .vault: "tray.full"
        }
    }
}

/// What the row under a note's title, and the icon's and the cover's own menus in the Properties panel, do.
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
}

/// Which additions a note offers and when the row that offers them shows.
enum NoteAdditionOffer {
    /// The properties that are the cover and the icon rather than details: the panel's other rows are details.
    static let pageLookKeys: Set<String> = NoteBanner.coverPropertyKeys.union([NoteIcon.propertyKey])

    /// What the note does not have yet, in the row's order. Frontmatter that is not valid YAML offers nothing: adding
    /// to it would mean rewriting YAML Graphite cannot read.
    static func offered(inNoteText noteText: String) -> [NoteAddition] {
        let source = noteText as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        guard frontmatterLength > 0 else { return NoteAddition.allCases }
        let frontmatter = source.substring(to: frontmatterLength)
        guard let yaml = try? MarkdownSemantics.parse(frontmatter).frontmatter, // Unreadable YAML: nothing is offered.
              let properties = NoteProperties.parse(yaml) else { return [] }
        return offered(for: properties)
    }

    /// Whether a frontmatter (the `---` lines included) holds properties Graphite can read.
    static func hasReadableProperties(inFrontmatter frontmatter: String) -> Bool {
        guard !frontmatter.isEmpty, let yaml = try? MarkdownSemantics.parse(frontmatter).frontmatter else { return false } // Unreadable: no.
        return NoteProperties.parse(yaml) != nil
    }

    /// What a note with `properties` does not have yet: an emoji while `icon` is missing or empty, a cover while
    /// `banner` is, details while no other property is written.
    static func offered(for properties: [NoteProperty]) -> [NoteAddition] {
        func hasValue(_ key: String) -> Bool {
            properties.contains { property in property.key.caseInsensitiveCompare(key) == .orderedSame && !property.value.displayText.isEmpty }
        }
        let hasDetails = properties.contains { property in !pageLookKeys.contains(property.key.lowercased()) }
        return NoteAddition.allCases.filter { addition in
            switch addition {
            case .emoji: !hasValue(NoteIcon.propertyKey)
            case .cover: !hasValue(NoteBanner.propertyKey)
            case .details: !hasDetails
            }
        }
    }

    /// Whether the note invites additions now: it has no text after its frontmatter, as a new note, or the keyboard
    /// is up with the cursor at the note's very start, where a tap on the title puts it.
    static func invitesAdditions(noteText: String, selection: NSRange, isTyping: Bool) -> Bool {
        let source = noteText as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        // Looked for in place, without copying the note's text, as this runs while the note is typed in.
        let bodyRange = NSRange(location: frontmatterLength, length: source.length - frontmatterLength)
        let firstVisibleCharacter = source.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, options: [], range: bodyRange)
        if firstVisibleCharacter.location == NSNotFound { return true }
        return isTyping && selection.length == 0 && selection.location <= frontmatterLength
    }
}
