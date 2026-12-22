/**
 * File: NotePictureEmbeds.swift
 * -----------------------------
 * Layer: Core
 * Description: The pictures and videos a note embeds, in reading order, which the picture viewer of the phone and the iPad
 *              swipes through.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import Foundation

/// One picture or video embedded in a note: the link as written and where it starts in the note's text.
public struct NotePictureEmbed: Equatable, Sendable {
    /// The link's target without its size or heading, `attachments/photo.jpg`.
    public let target: String
    /// Whether it is written `![[…]]` rather than `![…](…)`, which resolve differently.
    public let isWiki: Bool
    /// The offset of the embed's `!` in the note's text, in UTF-16 units.
    public let location: Int
    /// A video the system plays, shown as a page of its own among the pictures.
    public let isVideo: Bool

    public init(target: String, isWiki: Bool, location: Int, isVideo: Bool = false) {
        self.target = target
        self.isWiki = isWiki
        self.location = location
        self.isVideo = isVideo
    }
}

/// The pictures of a note in the order they are read: block pictures, pictures in tables,
/// callouts, lists and sentences alike, as the note's text has them, and with them its videos.
/// Code, `%%` comments and web addresses are left out, as the reading view draws none of them as
/// pictures or videos of the vault.
public enum NotePictureEmbeds {
    /// The videos a picture viewer shows among the pictures: the formats the system plays. WebM, which it cannot play,
    /// stays out.
    public static let videoFileExtensions: Set<String> = ["mp4", "mov", "m4v"]

    /// The picture embeds of a note's text, frontmatter included, in reading order.
    public static func pictures(inNoteText text: String) -> [NotePictureEmbed] {
        media(inNoteText: text).filter { embed in !embed.isVideo }
    }

    /// The picture and video embeds of a note's text, frontmatter included, in reading order: what the picture viewer of
    /// the phone and the iPad swipes through, a video full screen among the pictures (asked 2026-12-09).
    public static func media(inNoteText text: String) -> [NotePictureEmbed] {
        guard let semantics = try? MarkdownSemantics.parse(text) else { return [] } // Unreadable text: nothing to swipe.
        let comments = SortedRangeSet(ObsidianComments.commentRanges(inNoteText: text))
        return semantics.links.compactMap { link in
            guard link.isEmbed, !comments.intersects(NSRange(location: link.location, length: max(link.length, 1))) else { return nil }
            let target = WikiLinkResolver.pathPart(link.target).trimmingCharacters(in: .whitespaces)
            if isPicture(target: target, isWiki: link.isWiki) {
                return NotePictureEmbed(target: target, isWiki: link.isWiki, location: link.location)
            }
            if isVideo(target: target, isWiki: link.isWiki) {
                return NotePictureEmbed(target: target, isWiki: link.isWiki, location: link.location, isVideo: true)
            }
            return nil
        }
    }

    /// Whether a link target names a picture file of the vault: a picture's extension, and no web address.
    static func isPicture(target: String, isWiki: Bool) -> Bool {
        fileExtension(of: target, isWiki: isWiki).map { fileExtension in DocumentKind.imageFileExtensions.contains(fileExtension) } ?? false
    }

    /// Whether a link target names a video file of the vault the system plays.
    static func isVideo(target: String, isWiki: Bool) -> Bool {
        fileExtension(of: target, isWiki: isWiki).map { fileExtension in videoFileExtensions.contains(fileExtension) } ?? false
    }

    /// The lowercased extension of a vault file's link target; nil for an empty target or a web address.
    private static func fileExtension(of target: String, isWiki: Bool) -> String? {
        guard !target.isEmpty, !WikiLinkResolver.isExternalAddress(target, isWiki: isWiki) else { return nil }
        let decodedTarget = isWiki ? target : (target.removingPercentEncoding ?? target)
        return (decodedTarget as NSString).pathExtension.lowercased()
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
