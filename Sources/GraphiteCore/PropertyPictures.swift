/**
 * File: PropertyPictures.swift
 * ----------------------------
 * Layer: Core
 * Description: Which properties hold pictures, so that a picture picker opens for them instead of the keyboard, and the
 *              value a property has once files were chosen for it. No type is written for it: Obsidian knows none.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation

public enum PropertyPictures {
    /// The names a property for pictures usually has, in the singular; the plural of one counts too.
    static let usualNames: Set<String> = ["cover", "image", "photo", "picture", "poster", "thumbnail", "banner"]

    public static func isUsualName(_ name: String) -> Bool {
        let folded = name.trimmingCharacters(in: .whitespaces).lowercased()
        return usualNames.contains(folded) || (folded.hasSuffix("s") && usualNames.contains(String(folded.dropLast())))
    }

    /// Whether `text` is one link and nothing else, and to a picture: `[[photo.jpg]]`, or the Markdown link written where a
    /// name cannot be in a Wikilink.
    public static func isLinkToAPicture(_ text: String) -> Bool { link(in: text)?.isPicture == true }

    /// The link `text` is, when it is one link and nothing else.
    public static func link(in text: String) -> NoteFileLink? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let written = trimmed.hasPrefix("!") ? trimmed.dropFirst() : Substring(trimmed)
        let isWholeLink = (written.hasPrefix("[[") && written.hasSuffix("]]")) || (written.hasPrefix("[") && written.hasSuffix(")"))
        guard isWholeLink else { return nil }
        let links = NoteFileLink.links(inNoteText: trimmed)
        return links.count == 1 ? links.first : nil
    }

    /// Whether a file dropped on the property is linked in it. A number, a date, a checkbox, tags and other names take none.
    public static func takesFiles(_ value: PropertyValue, declaredType: PropertyType?) -> Bool {
        switch value {
        case .number, .checkbox, .date, .dateTime, .unsupported: false
        case .empty, .text, .list: [nil, .text, .multitext].contains(declaredType)
        }
    }

    /// Whether the property is read as one picture by what draws it: the first of several dropped on it is kept.
    public static func holdsOnlyOne(_ name: String) -> Bool { ["cover", "banner", "icon"].contains(name.lowercased()) }

    /// Whether the value, or each item of a list, links to a picture; nil for a value with nothing in it, which says nothing.
    public static func holdsPictures(_ value: PropertyValue) -> Bool? {
        switch value {
        case .empty: nil
        case .text(let text): text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : isLinkToAPicture(text)
        case .list(let items): items.isEmpty ? nil : items.allSatisfy(isLinkToAPicture)
        case .number, .checkbox, .date, .dateTime, .unsupported: false
        }
    }

    /// Whether most of the links the vault's notes write under a name are to pictures, counted by the notes that write
    /// them; nil when no note writes a value, and false for values that are no links.
    public static func holdsPictures(vaultValues: [(value: String, fileCount: Int)]) -> Bool? {
        guard !vaultValues.isEmpty else { return nil }
        var linkCount = 0, pictureCount = 0
        for (value, fileCount) in vaultValues {
            guard let link = link(in: value) else { continue }
            linkCount += fileCount
            if link.isPicture { pictureCount += fileCount }
        }
        return pictureCount * 2 > linkCount
    }

    /// `value` with the links chosen for it: added to a list, or in place of a single value, which several
    /// make a list.
    /// - Parameters:
    ///   - addsToList: The links go beside what is there, which makes a list of a single value.
    ///   - startsList: An empty value becomes a list all the same, as in a vault whose notes write lists under the name.
    /// - Returns: Nil when nothing changes: no link, or links the list has already.
    public static func value(_ value: PropertyValue, taking links: [String], addsToList: Bool, startsList: Bool = false) -> PropertyValue? {
        guard let firstLink = links.first else { return nil }
        let items: [String]
        switch value {
        case .list(let writtenItems): items = writtenItems
        case .empty, .text, .number, .checkbox, .date, .dateTime, .unsupported:
            let writtenText = value.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
            let makesList = addsToList || links.count > 1 || (startsList && writtenText.isEmpty)
            guard makesList else { return value == .text(firstLink) ? nil : .text(firstLink) }
            items = addsToList && !writtenText.isEmpty ? [value.displayText] : []
        }
        var updatedItems = items
        for link in links where !updatedItems.contains(link) { updatedItems.append(link) }
        return updatedItems == items ? nil : .list(updatedItems)
    }

    /// The file name a photo without a name of its own is saved under for a property: "Trip to Lisbon poster", as a cover's
    /// is "Trip to Lisbon cover".
    public static func fileStem(forProperty name: String, ofNoteNamed noteStem: String) -> String {
        let forbidden = FileNameRules.forbiddenCharacters.union(FileNameRules.controlCharacters).union(FileNameRules.linkBreakingCharacters)
        let allowedName = String(String.UnicodeScalarView(name.unicodeScalars.filter { scalar in !forbidden.contains(scalar) }))
            .trimmingCharacters(in: .whitespaces)
        return noteStem + " " + (allowedName.isEmpty ? "picture" : allowedName)
    }
}
