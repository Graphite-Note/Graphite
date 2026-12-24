/**
 * File: NoteLinksInspectorParts.swift
 * -----------------------------------
 * Layer: UI
 * Description: What the Links and Outline panels read from a note's text: its outline, numbered among headings that
 *              read the same, and its outgoing links; and what an empty list of mentions says.
 *
 * Authors: felixchvl, Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

extension NoteLinksInspector {
    /// What a list of mentions says while it is empty: that there are none only once they were looked for, for this note.
    enum MentionsStandIn: Equatable {
        case searching
        case noMentions

        /// Nil while there are mentions to list.
        init?(isEmpty: Bool, readPath: VaultPath?, shownPath: VaultPath) {
            guard isEmpty else { return nil }
            self = readPath == shownPath ? .noMentions : .searching
        }
    }

    /// The outline of a note's body, each heading numbered among those that read the same,
    /// so a jump reaches that heading rather than the first of them.
    nonisolated static func outlineHeadings(in body: String) -> [OutlineHeading] {
        var occurrencesByAnchor: [String: Int] = [:]
        return NotePreviewDocument.outline(of: body).enumerated().map { headingIndex, heading in
            let occurrence = occurrencesByAnchor[heading.anchor, default: 0]
            occurrencesByAnchor[heading.anchor] = occurrence + 1
            return OutlineHeading(id: headingIndex, level: heading.level, text: heading.text, shownParts: HeadingShownText.parts(of: heading.text),
                                  anchor: heading.anchor, occurrence: occurrence)
        }
    }

    /// A link this note makes, kept with its syntax: a Markdown link's target is a
    /// percent-encoded path relative to the note, which Wikilink rules would misread.
    struct OutgoingLink: Hashable, Sendable {
        let target: String
        let isWiki: Bool

        /// What following the link asks for: a Markdown link's heading is percent-encoded in the note (`Note.md#Second%20law`).
        var followedTarget: String { isWiki ? target : LinkLocator.markdownLinkTarget(destination: target) }

        /// Where a web or app address opens; nil for a link to a file of the vault.
        var externalLocation: URL? { WikiLinkResolver.externalLocation(of: target, isWiki: isWiki) }
    }

    /// Each distinct link of the text and the properties once, in target order.
    nonisolated static func outgoingLinks(in links: [NoteLink], properties: [BaseFrontmatterEntry] = []) -> [OutgoingLink] {
        let propertyLinks = BaseFrontmatter.writtenLinks(in: properties).map { link, _ in OutgoingLink(target: link.target, isWiki: link.isWiki) }
        return Set(links.map { link in OutgoingLink(target: link.target, isWiki: link.isWiki) } + propertyLinks).sorted { leftLink, rightLink in
            leftLink.target != rightLink.target ? leftLink.target < rightLink.target : leftLink.isWiki && !rightLink.isWiki
        }
    }
}
