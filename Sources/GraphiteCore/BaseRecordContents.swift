/**
 * File: BaseRecordContents.swift
 * ------------------------------
 * Layer: Core
 * Description: What of each file a base can read, so the index loads compact records for a base over a whole vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// What of each file a base can read: its properties named anywhere in the base's text,
/// and its tags and links only when the text can ask about them. A base over a whole
/// vault then holds compact records.
///
/// It is read from the text, not the parsed definition, so it never misses a name: a
/// property is kept when its name, ignoring case, appears anywhere in the base. Anything
/// that can read a property whose name the text does not hold keeps every property: the
/// note as a whole (`note`, `file.properties`, but not `file.properties.name`), a subscript that is not a quoted name,
/// `hasProperty`, links (a property's links are the file's links too), and a view type
/// Graphite does not draw.
public struct BaseRecordContents: Hashable, Sendable {
    public let keepsEveryProperty: Bool
    public let keepsTags: Bool
    public let keepsLinks: Bool
    /// The base's text in lower case; a property whose name it holds is kept.
    private let lowercasedBaseText: String
    /// The same without what `rewrittenSigns` holds.
    private let baseTextWithoutRewrittenSigns: String
    /// YAML writes `author's` as `author''s` in single quotes and may break a line at a space, and an expression writes
    /// `\"` for a quote, so a name with one of these is looked for without them.
    private static let rewrittenSigns = CharacterSet(charactersIn: "'\"\\").union(.whitespacesAndNewlines)

    /// Every property, tag and link: what `this`, lookups and anything outside a base read.
    public static let everything = BaseRecordContents(keepsEveryProperty: true, keepsTags: true, keepsLinks: true, lowercasedBaseText: "")

    private init(keepsEveryProperty: Bool, keepsTags: Bool, keepsLinks: Bool, lowercasedBaseText: String) {
        self.keepsEveryProperty = keepsEveryProperty
        self.keepsTags = keepsTags
        self.keepsLinks = keepsLinks
        self.lowercasedBaseText = keepsEveryProperty ? "" : lowercasedBaseText
        baseTextWithoutRewrittenSigns = Self.withoutRewrittenSigns(self.lowercasedBaseText)
    }

    /// What a base with this source text and these views can read.
    public init(baseSourceText: String, viewTypes: [BaseViewType]) {
        // A map view that names no icon property draws each note's own `icon`, which its text does not say.
        let namesDrawnUnsaid = viewTypes.contains(.map) ? "\n" + NoteIcon.propertyKey : ""
        let lowercasedText = (baseSourceText + namesDrawnUnsaid).lowercased()
        // A file's backlinks are other files' links, which the index answers without this file's own.
        let textBesidesBacklinks = lowercasedText.replacingOccurrences(of: #"\bbacklinks\b"#, with: "", options: .regularExpression)
        let keepsLinks = textBesidesBacklinks.contains("link") || textBesidesBacklinks.contains("embed")
        let drawsOnlyKnownViews = viewTypes.allSatisfy { viewType in
            if case .unsupported = viewType { return false }
            return true
        }
        let readsUnnamedProperties = keepsLinks || !drawsOnlyKnownViews || lowercasedText.contains("hasproperty")
            || lowercasedText.range(of: Self.wholeNotePattern, options: .regularExpression) != nil
            || lowercasedText.range(of: Self.computedSubscriptPattern, options: .regularExpression) != nil
        self.init(keepsEveryProperty: readsUnnamedProperties, keepsTags: lowercasedText.contains("tag"), keepsLinks: keepsLinks,
                  lowercasedBaseText: lowercasedText)
    }

    /// `note` or `file.properties` read as a whole (`note`, `note.keys()`) rather than through `note.name` or
    /// `note["name"]`. The key `properties:`, under which a base keeps its columns' names, reads nothing.
    private static let wholeNotePattern = #"\b(?:note|properties(?!["']?\s*:))\b(?!\s*\[)(?!\s*\.\s*\w+\b(?!\s*\())"#
    /// A subscript whose key is not a quoted name, such as `note[formula.key]` or `list[0]`.
    private static let computedSubscriptPattern = #"[\w)\]]\s*\[\s*[^"'\s]"#

    /// Whether a property with this name is kept. A name with letters outside ASCII is
    /// always kept, since lower-casing it may not give the text's spelling.
    public func keepsProperty(named key: String) -> Bool {
        if keepsEveryProperty || !key.unicodeScalars.allSatisfy(\.isASCII) { return true }
        let lowercasedKey = key.lowercased()
        if lowercasedBaseText.contains(lowercasedKey) { return true }
        guard lowercasedKey.rangeOfCharacter(from: Self.rewrittenSigns) != nil else { return false }
        let keyWithoutRewrittenSigns = Self.withoutRewrittenSigns(lowercasedKey)
        return keyWithoutRewrittenSigns.isEmpty || baseTextWithoutRewrittenSigns.contains(keyWithoutRewrittenSigns)
    }

    private static func withoutRewrittenSigns(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in !rewrittenSigns.contains(scalar) }))
    }

    /// The record with only what this keeps, as the index would have loaded it.
    public func compacted(_ record: BaseFileRecord) -> BaseFileRecord {
        if self == .everything { return record }
        return BaseFileRecord(path: record.path, size: record.size, createdDate: record.createdDate, modifiedDate: record.modifiedDate,
                              properties: record.properties.filter { entry in keepsProperty(named: entry.key) },
                              tags: keepsTags ? record.tags : [], links: keepsLinks ? record.links : [])
    }
}
