/**
 * File: VaultIndexPreparedFile.swift
 * ----------------------------------
 * Layer: Index
 * Description: A file's text read into what the index's rows hold, before the transaction that writes them.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

extension VaultIndex {
    /// A file parsed for the index and ready to be written.
    struct PreparedFile: Sendable {
        let file: IndexedFile
        let semantics: NoteSemantics?
        /// Each frontmatter property's key and its YAML structure encoded as JSON.
        let encodedProperties: [(key: String, encodedNode: String)]
        let propertyLinkTargets: [String]
        /// The links of the text as their rows hold them, worked out here rather than while the index is being written.
        let storedLinks: [StoredLink]
        /// The path and the text with their scripts set apart, each empty unless it writes them together (`ScriptsWrittenTogetherSearch`).
        let wordsSetApart: (path: String, body: String)
        /// The text with marks made part of their letters, for the few files that write them apart (`ComposedTextSearch`).
        let composedBody: String?

        struct StoredLink: Sendable {
            let target: String
            let foldedTarget: String
            let isWiki: Bool
            let isEmbed: Bool
        }

        /// The text full-text search reads. A canvas has none: its JSON is not prose, and
        /// Obsidian does not search canvases either. Nor has a drawing, read for its recordings only.
        var searchableText: String {
            VaultIndex.searchableText(of: file, isRead: semantics != nil)
        }

        var contentState: IndexedContentState {
            if semantics != nil { return .indexed }
            if isUnreadableCanvas { return .unreadableCanvas }
            if file.isUnreadableAsText { return .unreadableAsText }
            return file.isNotDownloaded ? .notDownloaded : .notRead
        }

        /// A canvas whose text was read but that Graphite cannot read as a canvas.
        var isUnreadableCanvas: Bool {
            semantics == nil && file.markdown != nil && DocumentKind(path: file.path) == .canvas
        }
    }

    private static func searchableText(of file: IndexedFile, isRead: Bool) -> String {
        isRead && !isReadForLinksOnly(file.path) ? file.markdown ?? "" : ""
    }

    /// Whether what is read of the file is not text to search: a canvas, and a drawing saved as a picture.
    static func isReadForLinksOnly(_ path: VaultPath) -> Bool {
        DocumentKind(path: path) == .canvas || DrawingRecordingReader.isPossibleDrawing(path)
    }

    /// The same of the column `files.basename`, in a query.
    static let isNotReadForLinksOnly = (["canvas"] + DrawingFormat.allCases.filter { format in format != .pdf }.map(\.fileExtension))
        .map { fileExtension in "files.basename NOT LIKE '%.\(fileExtension)'" }.joined(separator: " AND ")

    /// Whether a scan reads the file's text: notes, canvases for the links their cards make,
    /// and PDFs for the text of their text boxes (`PDFIndexText`).
    static func readsText(of path: VaultPath) -> Bool {
        let kind = DocumentKind(path: path)
        return kind == .markdown || kind == .canvas || kind == .pdf
    }

    /// Parses a file for the index. Static, so a scan runs it outside the actor and queries
    /// are not held up while a batch of notes is parsed.
    static func prepared(_ file: IndexedFile) throws -> PreparedFile {
        // Parsing leaves autoreleased objects behind; releasing them per note keeps a
        // batch of large notes from accumulating them until the batch ends.
        try autoreleasepool {
            let semantics: NoteSemantics?
            if let text = file.markdown, DocumentKind(path: file.path) == .canvas {
                semantics = try? CanvasLinks.semantics(ofCanvasText: text) // Unreadable: no links, and `isUnreadableCanvas` records it.
            } else if DrawingRecordingReader.isPossibleDrawing(file.path) {
                // A picture that names no recording stays one the index has nothing of, as every picture was.
                semantics = try file.markdown.flatMap { text in text.isEmpty ? nil : try NoteSemantics.pdfText(text) }
            } else if DocumentKind(path: file.path) == .pdf {
                semantics = try file.markdown.map(NoteSemantics.pdfText)
            } else {
                semantics = try file.markdown.map { text in try MarkdownSemantics.parse(text) }
            }
            let properties = semantics?.frontmatter.flatMap(BaseFrontmatter.entries(fromYAML:)) ?? []
            let encoder = JSONEncoder()
            // The names in an encoded value come in another order at each encoding unless sorted, and `facts(of:)` compares the text.
            encoder.outputFormatting = .sortedKeys
            let encodedProperties = try properties.map { entry in (key: entry.key, encodedNode: String(decoding: try encoder.encode(entry.node), as: UTF8.self)) }
            let propertyLinkTargets = BaseFrontmatter.writtenLinks(in: properties).map { link, isWrittenAsWikilink in
                Self.storedLinkTarget(link.target, isWiki: isWrittenAsWikilink, source: file.path)
            }
            let storedLinks = (semantics?.links ?? []).map { link in
                let target = Self.storedLinkTarget(link, source: file.path)
                return PreparedFile.StoredLink(target: target, foldedTarget: Self.foldedKey(target), isWiki: link.isWiki, isEmbed: link.isEmbed)
            }
            let pathWords = ScriptsWrittenTogetherSearch.words(of: file.path.rawValue)
            let bodyWords = ScriptsWrittenTogetherSearch.words(of: searchableText(of: file, isRead: semantics != nil))
            return PreparedFile(file: file, semantics: semantics, encodedProperties: encodedProperties,
                                propertyLinkTargets: propertyLinkTargets, storedLinks: storedLinks,
                                wordsSetApart: (path: pathWords.words, body: bodyWords.words), composedBody: bodyWords.composed)
        }
    }

    /// The switcher coalesces absent comparison keys to path (?1) and basename (?2).
    /// NULLIF uses binary comparison, preserving a normalized key when the bytes differ.
    static let fileRowUpsert = """
        INSERT INTO files (path, basename, title, size, modified, generation, contentIndexed, created,
                           path_key, name_key, folded_path, folded_name, sort_name)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULLIF(?, ?1), NULLIF(?, ?2), ?, ?, ?)
        ON CONFLICT(path) DO UPDATE SET basename=excluded.basename, title=excluded.title,
          size=excluded.size, modified=excluded.modified, generation=excluded.generation,
          contentIndexed=excluded.contentIndexed, created=excluded.created,
          path_key=excluded.path_key, name_key=excluded.name_key,
          folded_path=excluded.folded_path, folded_name=excluded.folded_name, sort_name=excluded.sort_name
        """
}
