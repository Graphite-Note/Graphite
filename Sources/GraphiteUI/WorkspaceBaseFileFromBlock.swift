/**
 * File: WorkspaceBaseFileFromBlock.swift
 * --------------------------------------
 * Layer: UI
 * Description: Turns a ```base block of a note into a `.base` file beside the note, and the block into the embed of
 *              that file, in one undoable edit of the note. The file holds the block's YAML as written, which is the
 *              same text Obsidian reads in either place.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Saves `yaml` as a new base file in the note's folder and replaces the block that holds it with an embed of the
    /// file. Returns what went wrong in words, or nil when the file was made and the note changed.
    func makeBaseFile(fromBlockWithYAML yaml: String, in notePath: VaultPath) async -> String? {
        guard let store else { return "Open a vault first." }
        guard let session = openMarkdownSession(at: notePath), !session.hasExternalConflict else {
            return "Open the note, and settle its conflict first, to turn its base into a file."
        }
        guard LivePreviewBlockScanner.firstBaseBlock(yaml: yaml, in: session.text) != nil else { return "The note no longer holds this base." }
        let path: VaultPath
        do {
            path = try await store.uniquePath(directory: notePath.parent, stem: notePath.stem + " Base", extension: "base")
            let text = yaml.hasSuffix("\n") ? yaml : yaml + "\n"
            _ = try await store.save(Data(text.utf8), at: path, expecting: .absent)
        } catch {
            var message: String?
            message.report(error)
            return message ?? "The base file could not be made."
        }
        refreshIndex(for: [path])
        let usesWikilinks = vaultSettings.usesWikilinks
        let target = await linkTarget(for: path, from: notePath, isForWikilink: usesWikilinks)
        guard let edit = Self.replacingBaseBlock(yaml: yaml, inNoteText: session.text, withEmbedOf: target, usesWikilinks: usesWikilinks) else {
            return "The base was saved as “\(path.name)”, but the note changed meanwhile, so it still holds the block."
        }
        session.apply(edit)
        await showInListings(path)
        return nil
    }

    /// The edit that puts the embed of `target` where the base block holding `yaml` is, keeping the line ending after the block.
    nonisolated static func replacingBaseBlock(yaml: String, inNoteText text: String, withEmbedOf target: String,
                                               usesWikilinks: Bool) -> MarkdownTextEdit? {
        guard let range = LivePreviewBlockScanner.firstBaseBlock(yaml: yaml, in: text) else { return nil }
        let blockText = (text as NSString).substring(with: range)
        let lineEnding = blockText.hasSuffix("\r\n") ? "\r\n" : (blockText.hasSuffix("\n") ? "\n" : "")
        let embed = BaseEmbedViewEditing.embedText(target: target, viewName: nil, usesWikilinks: usesWikilinks)
        return MarkdownTextEdit(range: range, replacement: embed + lineEnding,
                                selectionAfter: NSRange(location: range.location + (embed as NSString).length, length: 0))
    }
}
