/**
 * File: CommunityPluginHostVaultChanges.swift
 * -------------------------------------------
 * Layer: UI
 * Description: Which of the changes and moves reported in the vault's folder community plugins are told of, by their
 *              paths in the vault, and how the notes open in Graphite follow what plugins write.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

extension CommunityPluginHost {
    /// The vault paths of the locations, in order. Obsidian tells plugins nothing of hidden files; of those, only the
    /// ones of the configuration folder matter, which hold the plugins' own settings.
    nonisolated static func pathsPluginsHearOf(_ changedLocations: Set<URL>, root: URL) -> [String] {
        let rootPrefix = WorkspaceModel.comparablePath(of: root) + "/"
        return changedLocations.compactMap { location -> String? in
            let locationPath = WorkspaceModel.comparablePath(of: location)
            guard locationPath.hasPrefix(rootPrefix) else { return nil }
            let path = String(locationPath.dropFirst(rootPrefix.count))
            let isHidden = path.hasPrefix(".") || path.contains("/.")
            return isHidden && !path.hasPrefix(".obsidian/") ? nil : path
        }.sorted()
    }

    /// The changes the plugins' runtime is told of, each with the file's size and dates: asked for one by one, a sync's
    /// thousand files took a thousand messages, each answered on the main thread.
    nonisolated static func changesPluginsHearOf(_ changedLocations: Set<URL>, root: URL) -> [CommunityPluginReportedChange] {
        pathsPluginsHearOf(changedLocations, root: root).map { path in CommunityPluginReportedChange(path: path, root: root) }
    }

    /// A file or folder of the vault got another place, in Graphite or another app. The plugins are told at once and as
    /// Obsidian tells them, of one item renamed: as an item gone and another made, a plugin's open view of the file
    /// lost it, and with it the text not saved yet.
    func vaultItemDidMove(from oldLocation: URL, to newLocation: URL, root: URL) async {
        guard workspace?.store?.root == root,
              let oldPath = Self.pathsPluginsHearOf([oldLocation], root: root).first.flatMap({ path in try? VaultPath(path) }), // None: not followed.
              let newPath = Self.pathsPluginsHearOf([newLocation], root: root).first.flatMap({ path in try? VaultPath(path) }) else { return } // The same.
        await vaultItemDidMove(from: oldPath, to: newPath)
    }

    /// The same of a move in the vault open now. A location is read with the capitals its item has now, so the two of a
    /// rename that changed only those are given as paths.
    func vaultItemDidMove(from oldPath: VaultPath, to newPath: VaultPath) async {
        guard isRuntimeRunning, let store = workspace?.store, oldPath != newPath,
              // A file put in the old place again is a save by replacing it, not a move.
              (try? await store.fileExists(newPath)) == true, // Cannot be checked: not followed.
              (try? await store.hasLeft(oldPath, for: newPath)) == true else { return } // The same.
        // Plugins that stopped meanwhile hear nothing.
        let move = ["path": oldPath.rawValue, "destinationPath": newPath.rawValue]
        _ = try? await send(["operation": "vault.changes", "moves": [move]]) // Not answered: the vault's report of changes follows.
    }

    /// Files of the vault changed in another app or on another device: a plugin turned on here whose `main.js` was missing
    /// is looked at again.
    func pluginFilesMayHaveChanged(_ changedLocations: Set<URL>) async {
        guard isTurnedOnForVault, !isStartingPlugins,
              inventory.plugins.contains(where: { plugin in enabledList.isEnabled(plugin.id) && plugin.compatibility.blockers.contains(.missingMainScript) }),
              changedLocations.contains(where: { location in location.path.contains("/.obsidian/plugins/") }) else { return }
        await reloadInventory()
    }

    // MARK: Open notes a plugin changes

    /// Before a plugin changes a file in place (`vault.process`, `processFrontMatter`): text typed in the open note and not
    /// saved yet, in whichever window, is saved, so the plugin changes that text. Text typed between its read and its write
    /// refuses the write, and the runtime reads again.
    /// - Returns: Whether the operation can go on.
    func prepareOpenNote(at path: VaultPath, for operation: String) async -> Bool {
        guard let openNote = workspace?.openNoteTakingChanges(at: path), openNote.hasUnsavedChanges else { return true }
        guard operation != "vault.write" else { return false }
        try? await openNote.save() // A failure shows in the note, which keeps its text; the plugin then reads the file as it is.
        return true
    }

    /// A tab showing the file takes a plugin's write at once. The vault's own reports of changes settle for half a second
    /// first, and text typed meanwhile would stop the note's saving with a question about two versions. A file made in
    /// pieces (`vault.append`) is left to those reports, or it would be read again after each piece.
    func showWrittenFileInItsTab(at path: VaultPath, after operation: String) async {
        guard operation == "vault.write", let workspace else { return }
        guard let openNote = workspace.openMarkdownSession(at: path) else {
            await workspace.openNotesOfEveryWindow(at: path).first?.takeInWriteMadeByGraphite()
            await workspace.checkOpenDocumentsForExternalChanges(limitedTo: [path])
            return
        }
        let textBeforeWrite = openNote.text
        await openNote.takeInWriteMadeByGraphite()
        guard !openNote.text.isExactly(textBeforeWrite), openNote === workspace.markdownSession else { return }
        // The command that wrote the file goes on in the note's editor (`setCursor` after `processFrontMatter`).
        let activeDocument = activeDocumentDescription(includingEditor: true)
        // Without an answer the editor's next change is refused as made in an older text.
        _ = try? await send(["operation": "workspace.activeDocument", "activeDocument": activeDocument], timeout: .seconds(1)) // Late: it goes on.
    }
}
