/**
 * File: NotesOutsideTheIndex.swift
 * --------------------------------
 * Layer: Command Line
 * Description: Finds the notes a move could leave with a broken link because the index does not list them: those in a
 *              linked folder, or in a folder macOS shows as one file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

struct NotesOutsideTheIndex: Sendable {
    /// Moving more files than this reports every unlisted note, instead of searching each for so many names.
    private static let maximumSearchedNames = 200

    let vault: OpenVault
    let access: VaultFileAccess

    /// The notes and canvases the index does not list that hold the name of a moved file, or cannot be read.
    func mayLink(toAnyOf movedFiles: some Collection<VaultPath>, index: VaultIndex) async throws -> [VaultPath] {
        let linkingFiles = vault.walk.files.filter { path in [.markdown, .canvas].contains(DocumentKind(path: path)) }
        let listedFiles = Set(try await index.fileEntries().map(\.path))
        let unlistedFiles = linkingFiles.filter { path in !listedFiles.contains(path) }
        guard !unlistedFiles.isEmpty, movedFiles.count <= Self.maximumSearchedNames else { return unlistedFiles }
        let names = Set(movedFiles.flatMap(Self.spellings(ofNameOf:)))
        return unlistedFiles.filter { path in
            switch access.text(ofFileAt: vault.root.appending(path: path.rawValue), maximumBytes: VaultIndex.maximumIndexedNoteBytes) {
            case .success(let text):
                let searchedText = text.lowercased()
                return names.contains { name in searchedText.contains(name) }
            case .failure: return true
            }
        }
    }

    /// How a link may spell a file's name: as named, or percent-encoded in a Markdown link.
    private static func spellings(ofNameOf path: VaultPath) -> [String] {
        let stem = path.stem
        return [stem, stem.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? stem].map { name in name.lowercased() }
    }
}
