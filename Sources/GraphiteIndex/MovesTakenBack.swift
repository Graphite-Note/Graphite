/**
 * File: MovesTakenBack.swift
 * --------------------------
 * Layer: Index
 * Description: How a move that takes another one back writes the links of the notes and canvases it changes: as they were
 *              written before the first move, wherever they still reach the same files.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

extension VaultFileOperations {
    /// The most a move keeps of the notes it rewrote, for as long as the window can undo it: enough for the links of about a
    /// thousand ordinary notes. Beyond it the notes left have their links written as for any move.
    static let maximumBytesKeptBeforeMove = 4 * 1_048_576

    /// The text a move that is taken back gives a file again: the one from before the move, once each of its links means the
    /// file it means in `planned`, the text the rules of any move give. Another file made since may have taken the name a
    /// link was written with.
    /// - Returns: The earlier text with its byte order mark; nil when there is none that can be written.
    func textBeforeMove(of source: VaultPath, snapshot: FileSnapshot, planned: Data, planning: MovePlanning) async throws -> String? {
        guard let earlierData = planning.textsBeforeMove?[source]?.data(from: snapshot), earlierData != snapshot.data,
              let earlierText = String(data: earlierData, encoding: .utf8), let plannedText = String(data: planned, encoding: .utf8) else { return nil }
        let newSource = planning.moves[source] ?? source
        let isCanvas = DocumentKind(path: source) == .canvas
        let earlierParts = isCanvas ? try Self.linkSources(inCanvas: earlierData) : [(isPath: false, text: earlierText)]
        let plannedParts = isCanvas ? try Self.linkSources(inCanvas: planned) : [(isPath: false, text: plannedText)]
        guard earlierParts.count == plannedParts.count else { return nil }
        for (earlier, plannedPart) in zip(earlierParts, plannedParts) where earlier.text != plannedPart.text {
            // A card names its file by the whole path, which has one spelling.
            if earlier.isPath || plannedPart.isPath { return nil }
            let earlierLinks = try NoteLinkScanner.links(in: earlier.text), plannedLinks = try NoteLinkScanner.links(in: plannedPart.text)
            guard earlierLinks.count == plannedLinks.count else { return nil }
            for (earlierLink, plannedLink) in zip(earlierLinks, plannedLinks)
                where earlierLink.target != plannedLink.target || earlierLink.isWiki != plannedLink.isWiki {
                guard let reached = try await fileReached(by: earlierLink, from: newSource, among: planning.filesAfterMoves),
                      reached == (try await fileReached(by: plannedLink, from: newSource, among: planning.filesAfterMoves)) else { return nil }
            }
        }
        // Decoding drops a byte order mark, which the note had.
        let hasDroppedByteOrderMark = earlierData.starts(with: Self.byteOrderMark) && !earlierText.hasPrefix("\u{FEFF}")
        return (hasDroppedByteOrderMark ? "\u{FEFF}" : "") + earlierText
    }

    /// Whether a link is left alone. A note that stays in its folder reaches every file that does not move as before. When a
    /// move is taken back, which only puts back what was there, a link by a name is also left alone when it reaches `target`
    /// once the move is done: by an alias the note was called as meanwhile, or by whatever way. A note moved to the vault's
    /// top level and back, called as another one, left `[[Folder/Its name]]` in place of its name.
    func staysAsWritten(_ link: NoteLink, reaching previousTarget: VaultPath, thenAt target: VaultPath, isNameUnique: Bool,
                        context: LinkRewritingContext) async throws -> Bool {
        if target == previousTarget, context.newSource.parent == context.source.parent { return true }
        let writtenPath = LinkRewriter.writtenPath(of: link)
        guard context.takesMoveBack, !writtenPath.contains("/") else { return false }
        func isAlias() -> Bool {
            link.isWiki && !Self.names(target, in: writtenPath)
                && context.movedFileNames.foldedAliases.contains(WikiLinkResolver.caseFoldedKey(WikiLinkResolver.comparisonKey(writtenPath)))
        }
        guard !isNameUnique || !link.isWiki || isAlias() else { return false }
        return try await index.resolve(writtenPath, from: context.newSource, isWiki: link.isWiki, among: context.filesAfterMoves) == target
    }

    private func fileReached(by link: NoteLink, from source: VaultPath, among files: VaultFilesAfterMoves) async throws -> VaultPath? {
        try await index.resolve(LinkRewriter.writtenPath(of: link), from: source, isWiki: link.isWiki, among: files)
    }

    private static func linkSources(inCanvas data: Data) throws -> [(isPath: Bool, text: String)] {
        try CanvasFile(data: data).linkSources.map { linkSource in (isPath: linkSource.kind != .text, text: linkSource.value) }
    }
}
