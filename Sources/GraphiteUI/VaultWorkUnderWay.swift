/**
 * File: VaultWorkUnderWay.swift
 * -----------------------------
 * Layer: UI
 * Description: What a window is still doing to its vaults' files, which quitting and closing the window wait for.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import GraphiteApple
import GraphiteCore

/// The window's moves, renames and copies, each counted while it runs.
@MainActor
final class VaultWorkUnderWay {
    /// The moves and renames asked for, of an item or of a property in every note, from the request until all is written or a
    /// question about it is asked: quitting waits for them.
    let changesAskedFor = WorkUnderWay()
    /// Those of them that change files now. An item that has moved while the notes linking to it still name its old place
    /// must not be left so: Graphite stays open until they are written.
    let changesOfFiles = WorkUnderWay()
    /// The imports and copies of files and folders into the vault: quitting waits for them.
    let copies = WorkUnderWay()

    /// Whether quitting and closing have nothing here to wait for.
    var isEmpty: Bool { changesAskedFor.isEmpty && copies.isEmpty }
    /// Whether stopping now would leave files half changed or left out.
    var wouldBeCutOff: Bool { !changesOfFiles.isEmpty || !copies.isEmpty }

    /// Runs the part of a move or a rename that changes files one after another, such as an item and then the notes linking to it.
    /// - Parameter folderAccess: The permission for the vault's folder, held until the last file is written: the window may open
    ///   another vault before that, which ends its own hold on this folder.
    func changingFiles<Outcome>(in folderAccess: FolderAccess?, _ changeFiles: @MainActor () async -> Outcome) async -> Outcome {
        defer { withExtendedLifetime(folderAccess) {} }
        return await changesAskedFor.including { await changesOfFiles.including(changeFiles) }
    }
}
