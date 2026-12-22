/**
 * File: WorkspaceLinkTargets.swift
 * --------------------------------
 * Layer: UI
 * Description: How a link Graphite writes names a file of the vault, also in a folder whose name a Wikilink cannot hold (`C#`).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// The target that names `path` in a link written in `note`, in the vault's link format.
    /// - Parameter isForWikilink: The link will be a Wikilink where one can hold the target.
    func linkTarget(for path: VaultPath, from note: VaultPath, isForWikilink: Bool) async -> String {
        let target = LinkCompletion.linkTarget(for: path, from: note, settings: vaultSettings, isNameUnique: await isNameUnique(path, from: note))
        return isForWikilink ? await targetAWikilinkCanHold(target, for: path, from: note) : target
    }

    /// `target`, or where a folder of it cannot be in a Wikilink a path without that folder that reaches the file from `note`.
    /// `target` again where there is none: only a Markdown link can name the file then (`LinkRewriter.canBeWrittenInWikilink`).
    func targetAWikilinkCanHold(_ target: String, for path: VaultPath, from note: VaultPath) async -> String {
        // A link copied for any note is asked for from the file itself, and a shorter path could reach another file elsewhere.
        guard path != note, !LinkRewriter.canBeWrittenInWikilink(target) else { return target }
        for candidate in LinkRewriter.pathPartsAroundUnwritableFolders(linkingTo: path, from: note, writtenPath: target)
        where await resolveLink(candidate, from: note) == path { return candidate }
        return target
    }
}
