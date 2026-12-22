/**
 * File: NoteShareContents.swift
 * -----------------------------
 * Layer: Core
 * Description: Which files go with a note that is shared with its attachments: everything it embeds, followed through the
 *              notes and canvases it embeds, each file once.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// A file a note or a canvas shows, as its link is written.
public struct ShownFileLink: Hashable, Sendable {
    /// The link's target without its heading, block or page: `attachments/photo.jpg`.
    public let target: String
    /// Whether it is written `[[…]]` rather than `(…)`, which resolve differently.
    public let isWiki: Bool

    public init(target: String, isWiki: Bool) {
        self.target = target
        self.isWiki = isWiki
    }
}

/// The files a shared note needs to look elsewhere as it does in its vault. A note that is only linked stays out: a link
/// says where to read more, an embed is part of the page.
public struct NoteShareContents: Equatable, Sendable {
    /// The shared note first, then each file it needs, once, in the order the embeds are reached.
    public let files: [VaultPath]
    /// The embeds no file of the vault answers, as they are written, each once.
    public let unresolvedTargets: [String]

    /// The files of the vault a note's text shows: its embeds in reading order, then its cover and its picture icon, which
    /// are drawn above it. Code, `%%` comments and web addresses are left out, as the reading view draws none of them as
    /// files of the vault.
    public static func shownFiles(inNoteText text: String) -> [ShownFileLink] {
        guard let semantics = try? MarkdownSemantics.parse(text) else { return [] } // Unreadable text shows no files.
        let comments = SortedRangeSet(ObsidianComments.commentRanges(inNoteText: text))
        let embeds = semantics.links.compactMap { link -> ShownFileLink? in
            guard link.isEmbed, !comments.intersects(NSRange(location: link.location, length: max(link.length, 1))) else { return nil }
            return shownFile(target: link.target, isWiki: link.isWiki)
        }
        return embeds + picturesAboveNote(in: text, frontmatter: semantics.frontmatter)
    }

    /// The files a canvas shows: its file cards, its groups' backgrounds and what its text cards embed. A canvas Graphite
    /// cannot read shows none.
    public static func shownFiles(inCanvasText text: String) -> [ShownFileLink] {
        guard let semantics = try? CanvasLinks.semantics(ofCanvasText: text) else { return [] } // Damaged: only the canvas itself goes.
        return semantics.links.filter(\.isEmbed).compactMap { link in shownFile(target: link.target, isWiki: link.isWiki) }
    }

    /// Whether `path` is a file whose text can show other files, so its embeds are followed.
    public static func showsOtherFiles(_ path: VaultPath) -> Bool {
        switch DocumentKind(path: path) {
        case .markdown, .canvas: true
        case .pdf, .image, .media, .base, .other: false
        }
    }

    /// Follows the embeds of `note` through every level. A file reached twice is listed once and followed once, so notes
    /// that embed each other end.
    /// - Parameters:
    ///   - text: The text of an embedded note or canvas; nil when it cannot be read, which leaves its own embeds out.
    ///   - file: The file a link reaches from the file it is written in; nil when it reaches none.
    public static func gathered(from note: VaultPath, noteText: String, text: @Sendable (VaultPath) async -> String?,
                                file: @Sendable (ShownFileLink, VaultPath) async -> VaultPath?) async throws -> NoteShareContents {
        var files = [note]
        var gatheredFiles: Set<VaultPath> = [note]
        var unresolvedTargets: [String] = []
        var filesToFollow = [(path: note, links: shownFiles(inNoteText: noteText))]
        var followedFileCount = 0
        while followedFileCount < filesToFollow.count {
            let (source, links) = filesToFollow[followedFileCount]
            followedFileCount += 1
            for link in links {
                try Task.checkCancellation()
                guard let shownFile = await file(link, source) else {
                    if !unresolvedTargets.contains(link.target) { unresolvedTargets.append(link.target) }
                    continue
                }
                guard gatheredFiles.insert(shownFile).inserted else { continue }
                files.append(shownFile)
                guard showsOtherFiles(shownFile), let shownText = await text(shownFile) else { continue }
                let shownLinks = DocumentKind(path: shownFile) == .canvas ? shownFiles(inCanvasText: shownText) : shownFiles(inNoteText: shownText)
                filesToFollow.append((shownFile, shownLinks))
            }
        }
        return NoteShareContents(files: files, unresolvedTargets: unresolvedTargets)
    }

    /// A link to a file of the vault; nil for a web address, or for a link to a place in the note itself (`![[#Heading]]`).
    private static func shownFile(target: String, isWiki: Bool) -> ShownFileLink? {
        let path = WikiLinkResolver.pathPart(target).trimmingCharacters(in: .whitespaces)
        guard !path.isEmpty, !WikiLinkResolver.isExternalAddress(path, isWiki: isWiki) else { return nil }
        return ShownFileLink(target: path, isWiki: isWiki)
    }

    /// The cover (`banner`) and the picture icon (`icon`) that the properties name, where they are files of the vault.
    private static func picturesAboveNote(in text: String, frontmatter: String?) -> [ShownFileLink] {
        guard let frontmatter else { return [] }
        var sources = [NoteProperties.parse(frontmatter).flatMap(NoteBanner.init(properties:))?.source]
        if case .picture(let source)? = NoteIconEditing.icon(in: text) { sources.append(source) }
        return sources.compactMap { source in
            guard case .vaultFile(let linkTarget)? = source else { return nil }
            let link = NoteBanner.pictureLink(toTarget: linkTarget)
            return shownFile(target: link.target, isWiki: link.isWiki)
        }
    }
}
