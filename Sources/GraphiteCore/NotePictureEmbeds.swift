/**
 * File: NotePictureEmbeds.swift
 * -----------------------------
 * Layer: Core
 * Description: The pictures a note embeds, in reading order, which the phone's picture viewer swipes through.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation

/// One picture embedded in a note: the link as written and where it starts in the note's text.
public struct NotePictureEmbed: Equatable, Sendable {
    /// The link's target without its size or heading, `attachments/photo.jpg`.
    public let target: String
    /// Whether it is written `![[…]]` rather than `![…](…)`, which resolve differently.
    public let isWiki: Bool
    /// The offset of the embed's `!` in the note's text, in UTF-16 units.
    public let location: Int

    public init(target: String, isWiki: Bool, location: Int) {
        self.target = target
        self.isWiki = isWiki
        self.location = location
    }
}

/// The pictures of a note in the order they are read: block pictures, pictures in tables,
/// callouts, lists and sentences alike, as the note's text has them. Code, `%%` comments and
/// web addresses are left out, as the reading view draws none of them as pictures of the vault.
public enum NotePictureEmbeds {
    /// The picture embeds of a note's text, frontmatter included, in reading order.
    public static func pictures(inNoteText text: String) -> [NotePictureEmbed] {
        guard let semantics = try? MarkdownSemantics.parse(text) else { return [] } // Unreadable text: no pictures to swipe.
        let comments = SortedRangeSet(ObsidianComments.commentRanges(in: text))
        return semantics.links.compactMap { link in
            guard link.isEmbed, !comments.intersects(NSRange(location: link.location, length: max(link.length, 1))) else { return nil }
            let target = WikiLinkResolver.pathPart(link.target).trimmingCharacters(in: .whitespaces)
            guard isPicture(target: target, isWiki: link.isWiki) else { return nil }
            return NotePictureEmbed(target: target, isWiki: link.isWiki, location: link.location)
        }
    }

    /// Whether a link target names a picture file of the vault: a picture's extension, and no web address.
    static func isPicture(target: String, isWiki: Bool) -> Bool {
        guard !target.isEmpty, !WikiLinkResolver.isExternalAddress(target, isWiki: isWiki) else { return false }
        let decodedTarget = isWiki ? target : (target.removingPercentEncoding ?? target)
        let fileExtension = (decodedTarget as NSString).pathExtension.lowercased()
        return DocumentKind.imageFileExtensions.contains(fileExtension)
    }

    /// The pictures in order with each file once, where it is first embedded: a picture shown
    /// twice is one picture to swipe past.
    public static func distinctInOrder<Picture: Hashable>(_ pictures: [Picture]) -> [Picture] {
        var seen: Set<Picture> = []
        return pictures.filter { picture in seen.insert(picture).inserted }
    }

    /// "3 of 7": the place of a picture among the note's, counted from one; nil for a single picture.
    public static func positionText(index: Int, count: Int) -> String? {
        guard count > 1, index >= 0, index < count else { return nil }
        return "\(index + 1) of \(count)"
    }
}
