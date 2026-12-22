/**
 * File: EmbeddedFileChanges.swift
 * -------------------------------
 * Layer: UI
 * Description: How many times each picture, PDF, canvas or media file changed while the vault is open, by name, so
 *              that an embed is drawn again when its own file changes rather than with every change in the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// How many times each file an embed can show changed while the vault is open, as other apps report the changes, by
/// the file's name. Every embed was keyed on one counter for the whole vault (`WorkspaceModel.drawingVersion`), so each
/// drawing, picture and PDF of an open note was drawn again whenever iCloud reported a change anywhere (HUNT-426). An
/// embed now adds its own file's count to that counter, which still rises for what cannot be told by name.
///
/// Counted by name, not by path: an embed names its file (`![[photo.png]]`) before it is found in the vault, and two
/// files of one name only draw each other's embeds again.
@MainActor
@Observable
final class EmbeddedFileChanges {
    /// The count of each changed file, by `key(forName:)`.
    private(set) var changeCountsByName: [String: Int] = [:]

    /// Counts a change of each file.
    func recordChanges(of paths: [VaultPath]) {
        for path in paths { changeCountsByName[Self.key(forName: path.name), default: 0] += 1 }
    }

    /// How many times Graphite itself saved each PDF, by `key(forName:)`. Counted apart from the changes other apps
    /// report: a PDF's viewer in a note follows its own saves already, and would check its file again after each stroke.
    /// Only the picture of a part of a page (`PDFEmbed`) reads these.
    private(set) var saveCountsByName: [String: Int] = [:]

    /// Counts a save of the PDF by Graphite.
    func recordSave(of path: VaultPath) {
        saveCountsByName[Self.key(forName: path.name), default: 0] += 1
    }

    /// How many times Graphite saved the PDF.
    func saveCount(of path: VaultPath) -> Int {
        saveCountsByName[Self.key(forName: path.name)] ?? 0
    }

    /// How many times the file changed.
    func changeCount(of path: VaultPath) -> Int {
        changeCountsByName[Self.key(forName: path.name)] ?? 0
    }

    /// How many times the file an embed names changed: a Wikilink's name or a Markdown link's path, with or without a
    /// heading or page after `#`.
    func changeCount(ofEmbedTarget target: String) -> Int {
        guard !changeCountsByName.isEmpty else { return 0 }
        return changeCountsByName[Self.key(forEmbedTarget: target)] ?? 0
    }

    /// The counts as they are now, for work done away from the main actor (`ReadingConfiguration.embeddedFileChangeCounts`).
    var counts: EmbeddedFileChangeCounts { EmbeddedFileChangeCounts(changeCountsByName: changeCountsByName) }

    nonisolated static func key(forName name: String) -> String {
        WikiLinkResolver.caseFoldedKey(name)
    }

    /// The file name an embed names. A name without an extension is a note's, as links to notes leave out `.md`.
    nonisolated static func key(forEmbedTarget target: String) -> String {
        let pathPart = WikiLinkResolver.pathPart(target)
        let decodedPath = pathPart.removingPercentEncoding ?? pathPart
        let name = decodedPath.split(separator: "/").last.map(String.init) ?? decodedPath
        return key(forName: (name as NSString).pathExtension.isEmpty ? name + ".md" : name)
    }
}

/// A copy of `EmbeddedFileChanges`' counts, which the reading view's build reads away from the main actor.
struct EmbeddedFileChangeCounts: Sendable, Equatable {
    var changeCountsByName: [String: Int] = [:]

    func changeCount(of path: VaultPath) -> Int {
        changeCountsByName[EmbeddedFileChanges.key(forName: path.name)] ?? 0
    }

    func changeCount(ofEmbedTarget target: String) -> Int {
        guard !changeCountsByName.isEmpty else { return 0 }
        return changeCountsByName[EmbeddedFileChanges.key(forEmbedTarget: target)] ?? 0
    }
}

extension WorkspaceModel {
    /// The version to draw a file of the vault at: the changes of files that cannot be told by name and its own.
    func fileVersion(of path: VaultPath) -> Int {
        drawingVersion + embeddedFileChanges.changeCount(of: path)
    }
}
