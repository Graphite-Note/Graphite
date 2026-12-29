/**
 * File: WorkspaceLinkedFiles.swift
 * --------------------------------
 * Layer: UI
 * Description: The vault's files a note names, in reading order: what a property of that note offers first.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Links looked up at most: a note of hundreds of links shows its first ones without a wait.
    private static let maximumLinksLookedUp = 200

    /// The files the open note at `notePath` links to or embeds, its properties included, each once in reading order, as
    /// its text stands now. Empty for a note that is not open.
    /// - Parameter picturesOnly: Looks up only the links written with a picture's extension.
    func filesLinked(inNoteAt notePath: VaultPath, picturesOnly: Bool = false) async -> [VaultPath] {
        guard let session = tabDocuments.values.compactMap(\.markdownSession).first(where: { session in session.path == notePath }) else { return [] }
        let text = session.text
        let links = await Task.detached(priority: .userInitiated) { NoteFileLink.links(inNoteText: text) }.value
        var files: [VaultPath] = []
        for link in links.filter({ link in !picturesOnly || link.isPicture }).prefix(Self.maximumLinksLookedUp) {
            if let path = await resolveLink(link.target, from: notePath, isWiki: link.isWiki) { files.append(path) }
        }
        return NotePictureEmbeds.distinctInOrder(files)
    }
}
