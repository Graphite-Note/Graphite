/**
 * File: NoteSections.swift
 * ------------------------
 * Layer: Core
 * Description: The headings, blocks and footnotes of a note that a link can name after a #, found as Obsidian finds
 *              them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// What a link names after the first `#` of its target.
public enum NoteSubpath: Equatable, Hashable, Sendable {
    /// One heading, or a path of headings (`Parent#Child`).
    case heading(String)
    case block(String)
    case footnote(String)

    /// Nil for a target without a `#`, or with nothing after it: the link names the whole note.
    public init?(ofTarget target: String) {
        guard let separator = target.firstIndex(of: "#") else { return nil }
        let names = target[target.index(after: separator)...].split(separator: "#").map(String.init)
        guard let firstName = names.first else { return nil }
        if names.count == 1, firstName.hasPrefix("[^"), firstName.hasSuffix("]") {
            self = .footnote(String(firstName.dropFirst(2).dropLast()))
        } else if names.count == 1, firstName.hasPrefix("^") {
            self = .block(String(firstName.dropFirst()))
        } else {
            self = .heading(names.joined(separator: "#"))
        }
    }

    /// As a link writes it, after the `#`.
    public var text: String {
        switch self {
        case .heading(let heading): heading
        case .block(let identifier): "^" + identifier
        case .footnote(let identifier): "[^" + identifier + "]"
        }
    }
}

/// The sections of one note, read once for all the links into it.
///
/// This is what Obsidian's `resolveSubpath` answers (1.15.1). Graphite itself opens two links more: one that spells a heading as
/// GitHub does (`#my-heading`), and one that writes a `#` of the heading's own text (`#C# basics`). They do nothing in Obsidian,
/// so a check of a vault both open does not count them as answered.
public struct NoteSections: Sendable {
    private struct Heading {
        let level: Int
        let key: String
    }

    private let headings: [Heading]
    private let blockIdentifiers: Set<String>
    private let footnoteIdentifiers: Set<String>

    public init(noteText: String) {
        let source = noteText as NSString
        let body = source.substring(from: FrontmatterLocator.length(in: source))
        headings = NotePreviewDocument.outline(of: body).map { heading in
            Heading(level: heading.level, key: NotePreviewDocument.headingLinkKey(forAnchor: heading.anchor))
        }
        blockIdentifiers = Set(NoteBlocks.blocks(in: body).compactMap { block in block.identifier?.lowercased() })
        footnoteIdentifiers = Set(Footnotes.parse(body).definitions.map(\.label))
    }

    public func holds(_ subpath: NoteSubpath) -> Bool {
        switch subpath {
        case .block(let identifier): blockIdentifiers.contains(identifier.lowercased())
        case .footnote(let identifier): footnoteIdentifiers.contains(identifier)
        case .heading(let path): holdsHeadings(path.split(separator: "#").map(String.init))
        }
    }

    /// Whether the note has these headings in order, each deeper than the one before it.
    private func holdsHeadings(_ names: [String]) -> Bool {
        let keys = names.map { name in NotePreviewDocument.headingLinkKey(forAnchor: NotePreviewDocument.anchor(forHeading: name)) }
        var matchedCount = 0
        var matchedLevel = 0
        for heading in headings where heading.level > matchedLevel && heading.key == keys[matchedCount] {
            matchedCount += 1
            matchedLevel = heading.level
            if matchedCount == keys.count { return true }
        }
        return false
    }
}
