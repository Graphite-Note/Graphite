/**
 * File: NoteExclusions.swift
 * --------------------------
 * Layer: Core
 * Description: What a person keeps out of the system's index in one vault: folders, single files, tags and properties.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// What is kept out of the system's index in one vault. Names are compared without case, as the file systems of most
/// devices and Obsidian's tags do: where it is unclear whether a note is meant, it stays out.
public struct NoteExclusions: Codable, Equatable, Sendable {
    /// A property that keeps its note out: with any value, or with one value.
    public struct Property: Codable, Hashable, Sendable {
        public let name: String
        /// Nil for any value, an empty one included. Compared with a text, number or date as written, and with each
        /// item of a list.
        public let value: String?

        public init(name: String, value: String? = nil) {
            self.name = name
            self.value = value
        }
    }

    /// Folders, with everything inside them. The vault's root keeps the whole vault out.
    public var folders: Set<VaultPath>
    public var files: Set<VaultPath>
    /// Tags without their `#`, each with the tags nested under it.
    public var tags: Set<String>
    public var properties: Set<Property>

    public init(folders: Set<VaultPath> = [], files: Set<VaultPath> = [], tags: Set<String> = [], properties: Set<Property> = []) {
        self.folders = folders
        self.files = files
        self.tags = tags
        self.properties = properties
    }

    /// Whether a note's text has to be read to know if it is kept out. A note that cannot be read is then kept out.
    public var dependOnContents: Bool { !tags.isEmpty || !properties.isEmpty }

    /// Whether the place of the file keeps it out, whatever is in it.
    public func excludesFile(at path: VaultPath) -> Bool {
        guard !folders.isEmpty || !files.isEmpty else { return false }
        let pathKey = WikiLinkResolver.caseFoldedKey(path.rawValue)
        if files.contains(where: { file in WikiLinkResolver.caseFoldedKey(file.rawValue) == pathKey }) { return true }
        return folders.contains { folder in folder == .root || pathKey.hasPrefix(WikiLinkResolver.caseFoldedKey(folder.rawValue) + "/") }
    }

    /// Whether the note is kept out by its place or by its text, for a reader that has the file and no index. A note whose
    /// properties cannot be read is kept out when tags or properties decide.
    public func excludesNote(at path: VaultPath, markdown: String) -> Bool {
        if excludesFile(at: path) { return true }
        guard dependOnContents else { return false }
        guard let semantics = try? MarkdownSemantics.parse(markdown) else { return true } // Unreadable: kept out.
        guard let entries = BaseFrontmatter.entries(fromYAML: semantics.frontmatter ?? "") else { return true }
        return semantics.tags.contains(where: excludesNotes(tagged:)) || entries.contains(where: excludesNotes(with:))
    }

    /// Whether a note with this tag, without its `#`, is kept out.
    public func excludesNotes(tagged tag: String) -> Bool {
        tags.contains { excludedTag in TagSyntax.tag(tag, isWithin: excludedTag) }
    }

    /// Whether one of the properties that keep notes out has this name.
    public func namesProperty(_ name: String) -> Bool {
        properties.contains { excluded in Self.isSame(excluded.name, name) }
    }

    /// Whether a note with this property is kept out.
    public func excludesNotes(with property: BaseFrontmatterEntry) -> Bool {
        properties.contains { excluded in
            guard Self.isSame(excluded.name, property.key) else { return false }
            guard let value = excluded.value else { return true }
            return Self.scalars(of: property.node).contains { scalar in Self.isSame(scalar, value) }
        }
    }

    private static func scalars(of node: BaseFrontmatterNode) -> [String] {
        switch node {
        case .scalar(let text, _): [text]
        case .sequence(let items): items.flatMap(scalars(of:))
        case .mapping: []
        }
    }

    private static func isSame(_ firstText: String, _ secondText: String) -> Bool {
        let keys = [firstText, secondText].map { text in WikiLinkResolver.caseFoldedKey(text.trimmingCharacters(in: .whitespaces)) }
        return keys[0] == keys[1]
    }
}
