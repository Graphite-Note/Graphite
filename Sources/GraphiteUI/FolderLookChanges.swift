/**
 * File: FolderLookChanges.swift
 * -----------------------------
 * Layer: UI
 * Description: Which folders' looks are being changed in a vault, and which changed lately, so that a listing in any window
 *              does not take a folder's former look, read just before the new one was written, for a look changed in Finder.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

/// The changes of folder looks Graphite makes in one vault, from the choice until the folder's attributes are written: one
/// for all windows on the vault (`ProcessServices.folderLookChanges(forVault:)`).
@MainActor
final class FolderLookChanges {
    /// The last look being written; the next one waits for it.
    var lastWrite: Task<WrittenLook, Never>?
    /// The styles deleted folders had, by the path deleted, for the deletion's Undo.
    var stylesOfDeletedFolders: [VaultPath: Task<[VaultPath: FolderStyle], Never>] = [:]
    /// How many changes have ended. A read of looks notes it when it begins.
    private(set) var endedCount = 0
    /// How many changes of a folder are under way.
    private var changesUnderWay: [VaultPath: Int] = [:]
    /// What `endedCount` became when a folder's last change ended; only folders given a look since the vault opened are in it.
    private var lastEndings: [VaultPath: Int] = [:]
    /// The windows' looks of this vault's folders.
    private let shownLooks = NSHashTable<LibraryFolderLooks>.weakObjects()

    /// The pictures the vault's folders last had as their icons in Finder.
    let writtenIcons: WrittenFolderIcons

    /// - Parameter writtenIcons: What the device keeps of the vault; without it, what is learned lasts for this run.
    nonisolated init(writtenIcons: WrittenFolderIcons = WrittenFolderIcons()) {
        self.writtenIcons = writtenIcons
    }

    func begin(for folder: VaultPath) {
        changesUnderWay[folder, default: 0] += 1
    }

    func end(for folder: VaultPath) {
        let remainingChanges = changesUnderWay[folder, default: 0] - 1
        changesUnderWay[folder] = remainingChanges > 0 ? remainingChanges : nil
        endedCount += 1
        lastEndings[folder] = endedCount
    }

    func isUnderWay(for folder: VaultPath) -> Bool { changesUnderWay[folder] != nil }

    /// Whether a change of the folder ended after `endedCount` was `earlierCount`.
    func hasEnded(for folder: VaultPath, since earlierCount: Int) -> Bool {
        lastEndings[folder, default: 0] > earlierCount
    }

    func addShownLooks(_ looks: LibraryFolderLooks) { shownLooks.add(looks) }

    /// Shows a look one window has written in the other windows too: a listing of theirs left the folder alone meanwhile.
    func showWrittenLook(_ look: FinderFolderLook, of folder: VaultPath, writtenBy writer: LibraryFolderLooks) {
        for looks in shownLooks.allObjects where looks !== writer { looks.take(look, of: folder, styles: writer.styles) }
    }
}

/// What a folder shows after a look was written to it.
struct WrittenLook: Sendable {
    let isWritten: Bool
    let look: FinderFolderLook
    /// The files behind the folder's icon, for a look with a picture; nil while the picture waits for sync.
    let iconFiles: FolderIconFiles?
}
