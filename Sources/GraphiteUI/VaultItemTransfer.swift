/**
 * File: VaultItemTransfer.swift
 * -----------------------------
 * Layer: UI
 * Description: A file or folder being dragged, with the vault it comes from.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore

/// A file or folder dragged in the sidebar or the library.
struct VaultItemTransfer: Codable, Transferable {
    let path: String
    /// Where the file is on disk, so a drag out of Graphite gives Files, the Finder or another app
    /// the file itself. Not encoded: a drop inside Graphite needs the vault path only.
    var fileLocation: URL?
    /// The folder of the vault the item comes from: two windows can show two vaults, and
    /// `path` means something else in the other one. Nil from a drag that does not say, which
    /// counts as coming from the vault it lands in.
    var vaultRoot: URL?
    /// Saves the item's edits before another app is given its file. Not encoded.
    var saveEdits: (@MainActor @Sendable () async -> Void)?

    init(path: String, fileLocation: URL? = nil, vaultRoot: URL? = nil) {
        self.path = path
        self.fileLocation = fileLocation
        self.vaultRoot = vaultRoot
    }

    private enum CodingKeys: String, CodingKey { case path, vaultRoot }

    /// The item's path, when it comes from the vault at `root`.
    func path(inVaultAt root: URL?) -> VaultPath? {
        guard !isFromAnotherVault(than: root) else { return nil }
        return try? VaultPath(path) // A path no vault can hold moves nothing.
    }

    /// Whether the item comes from a vault other than the one at `root`.
    func isFromAnotherVault(than root: URL?) -> Bool {
        guard let vaultRoot, let root else { return false }
        return vaultRoot.standardizedFileURL.resolvingSymlinksInPath() != root.standardizedFileURL.resolvingSymlinksInPath()
    }

    /// The name a drag of `entry` gives: a file's own, with its extension; none for a folder.
    static func suggestedName(of entry: VaultEntry) -> String? {
        entry.isDirectory ? nil : entry.path.name
    }

    /// Where the item is on disk, from what the drag carries.
    var sourceLocation: URL? {
        vaultRoot?.appendingPathComponent(path)
    }

    static var transferRepresentation: some TransferRepresentation {
        // The vault item first: a drop in Graphite moves it. Other apps take the file.
        CodableRepresentation(contentType: .graphiteVaultItem)
        FileRepresentation(exportedContentType: .item) { transfer in
            SentTransferredFile(try await transfer.savedFile(), allowAccessingOriginalFile: true)
        }
    }

    /// The file on disk, with the item's edits saved into it.
    func savedFile() async throws -> URL {
        guard let fileLocation else { throw CocoaError(.fileNoSuchFile) }
        await saveEdits?()
        return fileLocation
    }
}

/// A note dragged from a base's board or calendar. A column or a day it is dropped on reads `text`; a note's text, the
/// file list and a PDF read the note itself, as from a drag of the file list: a note gets a link to it, not `text`.
struct BaseNoteDragItem: Transferable {
    let path: VaultPath
    let vaultRoot: URL
    /// What the board or the calendar needs of the drag.
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: { item in VaultItemTransfer(path: item.path.rawValue, vaultRoot: item.vaultRoot) })
        ProxyRepresentation(exporting: { item in item.text })
    }
}

extension UTType {
    /// Declared in the app's Info.plist; used only for drags inside Graphite.
    static let graphiteVaultItem = UTType(exportedAs: "com.graphite.study.vault-item")

    /// The types of drags that mean something only where Graphite takes them itself. They count as data, as the system asks
    /// of a declared type, but are no files: a tab or a property let go on a folder or a note was saved there as one.
    static let ofGraphitesOwnDrags: Set<UTType> = [.graphiteTab, .graphitePDFPage, .graphiteSectionLink, .graphitePropertyRow, .graphiteNotePicture]
}
