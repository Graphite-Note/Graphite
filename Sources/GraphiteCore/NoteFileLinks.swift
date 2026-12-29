/**
 * File: NoteFileLinks.swift
 * -------------------------
 * Layer: Core
 * Description: The files of the vault a note's text names, in reading order: what a property of the note offers first.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation

/// A file a note links to or embeds, as the note writes it.
public struct NoteFileLink: Hashable, Sendable {
    /// The link's target without its size or heading, `attachments/photo.jpg`.
    public let target: String
    /// Whether it is written `[[…]]` rather than `[…](…)`, which resolve differently.
    public let isWiki: Bool

    public init(target: String, isWiki: Bool) {
        self.target = target
        self.isWiki = isWiki
    }

    /// Whether the link is written with a picture's extension.
    public var isPicture: Bool { NotePictureEmbeds.isPicture(target: target, isWiki: isWiki) }

    /// The links and embeds of a note's text, its properties included, each target once, in reading order. Comments and
    /// web addresses are left out.
    public static func links(inNoteText text: String) -> [NoteFileLink] {
        guard let writtenLinks = try? NoteLinkScanner.links(in: text) else { return [] } // Unreadable text: it names no file.
        let comments = SortedRangeSet(ObsidianComments.commentRanges(inNoteText: text))
        let links = writtenLinks.compactMap { link -> NoteFileLink? in
            guard !comments.intersects(NSRange(location: link.location, length: max(link.length, 1))) else { return nil }
            let target = WikiLinkResolver.pathPart(link.target).trimmingCharacters(in: .whitespaces)
            guard !target.isEmpty, !WikiLinkResolver.isExternalAddress(target, isWiki: link.isWiki) else { return nil }
            return NoteFileLink(target: target, isWiki: link.isWiki)
        }
        return NotePictureEmbeds.distinctInOrder(links)
    }
}
