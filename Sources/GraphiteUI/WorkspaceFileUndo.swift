/**
 * File: WorkspaceFileUndo.swift
 * -----------------------------
 * Layer: UI
 * Description: Taking back the last deletion, move, rename or batch of them in the file list, and a marker dragged on
 *              the vault's map, deleting at once or asking first by `FileDeletionPolicy`, and the link a file's menu copies.
 *
 * Authors: Bahey Shalash
 * Version: 0.18
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// Whether deleting from the file list asks first (`FileDeletionPolicy`): told from where the vault lives, before the
    /// item goes, as where the system's trash is out of reach there is no Undo.
    /// - Parameter undoIsVisible: True from the file list (a swipe, its menu, its Select bar), where the Undo bar shows: the
    ///   iPhone's list and the iPad's sidebar then ask only before deleting for good. False from everywhere else, which
    ///   keeps the vault's confirmation.
    func deletionAsksFirst(undoIsVisible: Bool) -> Bool {
        let trashIsUndoable = store.map { store in
            VaultTrashReach.systemTrashCanBeUndone(vaultFolder: store.root, applicationHome: URL(fileURLWithPath: NSHomeDirectory()))
        } ?? true
        return FileDeletionPolicy.asksFirst(method: vaultSettings.deletionMethod, confirmsDeletion: vaultSettings.confirmsDeletion,
                                            undoIsVisible: undoIsVisible, trashIsUndoable: trashIsUndoable)
    }

    /// Deletes at once, or asks first (`deletionAsksFirst(undoIsVisible:)`).
    func requestDeletion(of path: VaultPath, undoIsVisible: Bool = false) async {
        if deletionAsksFirst(undoIsVisible: undoIsVisible) { deletionQuestions.item = path } else { await delete(path) }
    }

    /// Offers Undo for a deletion that went to a trash Graphite can move the item back from. Where the system's trash is out
    /// of reach (iCloud Drive's, a file provider's), nothing claims an undo: a notice says where the item is.
    func offerUndoOfDeletion(of path: VaultPath, removedFiles: [VaultPath], outcome: DeletionOutcome, trashedLocation: URL?) {
        if let trashedLocation {
            fileUndo.present(.deletion(path: path, removedFiles: removedFiles, trashedLocation: trashedLocation))
        } else if outcome == .movedToSystemTrash {
            notice = "“\(path.name)” is in the Trash, which Graphite cannot undo from on this storage. \(Self.systemTrashRecovery)"
        }
    }

    /// Offers Undo for a note New Note has just made and opened: the bar is there when the person goes straight back to
    /// the list, as after a pull that went further than meant.
    func offerUndoOfNewNote(at path: VaultPath) {
        fileUndo.present(.newNote(path: path))
    }

    /// Takes an unwanted new note away, as any deletion goes. One that has been written in meanwhile is asked about first.
    private func takeBackNewNote(at path: VaultPath) async {
        guard let store else { return }
        do {
            try await saveOpenDocuments(beforeChanging: [path])
            let text = try await store.read(path).data
            if text.isEmpty { await delete(path) } else { deletionQuestions.item = path }
        } catch { errorMessage.report(error) }
    }

    /// Undo in the new note itself: back to the note before it, as its Back button goes, and the new note away. Taken away
    /// alone, its tab went with it, and a note of another tab came in front.
    /// - Returns: Whether a note was there to go back to.
    @discardableResult func undoNewNoteInFront() async -> Bool {
        let hasNoteBefore = layout.historyTarget(ofTab: layout.activeTab.id, steps: -1) != nil
        if hasNoteBefore { await moveInHistory(steps: -1) }
        await undoLastFileAction()
        return hasNoteBefore
    }

    /// Takes the last deletion, move, rename or batch back, from the bar's Undo or the window's. The bar goes once it is
    /// done; a failure is reported as any file action's is.
    func undoLastFileAction() async {
        await undoLastAction(of: fileUndo)
    }

    /// Where the person finds an item of the system's trash themselves.
    private static var systemTrashRecovery: String {
        #if os(macOS)
        return "Put it back from the Trash in the Finder."
        #else
        return "Recover it in the Files app, under Recently Deleted."
        #endif
    }

    /// Takes back the last action `undo` offers, such as the vault map's marker drag (its own `FileUndoModel`). An item whose
    /// old name another item has now, or whose move back is refused, stays where it is, and its Undo stays, to be tried again.
    func undoLastAction(of undo: FileUndoModel) async {
        guard let action = undo.lastAction else { return }
        undo.clear()
        undo.isUndoing = true
        defer { undo.isUndoing = false }
        let storeOfAction = store
        let earlierMessages = messages
        let actionsToTryAgain = await workUnderWay.changesAskedFor.including { await reverseAndList(action) } // Quitting waits for all of a batch.
        if messages == earlierMessages { commitFeedback.play() }
        // Another vault may have opened meanwhile, where these actions mean nothing.
        if store === storeOfAction { undo.keepForAnotherTry(actionsToTryAgain) }
    }

    private func reverseAndList(_ action: FileUndoAction) async -> [FileUndoAction] {
        let storeOfAction = store
        var itemsPutBack = ItemsToList()
        let actionsToTryAgain = await reverse(action, listing: &itemsPutBack)
        if store === storeOfAction { await showInListings(itemsPutBack.takeAll()) }
        return actionsToTryAgain
    }

    /// Takes one action back; a batch's actions, the last first.
    /// - Parameter itemsPutBack: The items back from the trash that the file lists are still to be told of.
    /// - Returns: The actions not taken back that can be tried again, oldest first: another item has the old name, or the
    ///   move back, out of the trash too, was refused or still asks about links.
    private func reverse(_ action: FileUndoAction, listing itemsPutBack: inout ItemsToList) async -> [FileUndoAction] {
        switch action {
        case .deletion(let path, let removedFiles, let trashedLocation):
            guard let store else { return [] }
            do {
                try await store.restore(path, fromTrash: trashedLocation)
                refreshIndex(for: removedFiles)
                await tellOpenTabsOfReturn(of: [path] + removedFiles)
                await bringBackFolderStyles(inside: path)
                await showInListings(itemsPutBack.add(path))
            } catch GraphiteError.conflict {
                errorMessage = "“\(path.name)” could not be put back, because “\(path.rawValue)” exists again. Rename or move that one, then undo again."
                return [action]
            } catch {
                // Never claimed as undone: the item is still in the trash, which this storage may not let Graphite reach.
                let isInVaultTrash = trashedLocation.standardizedFileURL.path.hasPrefix(store.root.standardizedFileURL.path + "/")
                let recovery = isInVaultTrash ? "Look for it in the vault's “.trash” folder." : Self.systemTrashRecovery
                errorMessage = "“\(path.name)” could not be put back from the trash. \(recovery)"
                // Refused, as by a folder locked meanwhile: its Undo works once the folder can be written in again.
                if FileManager.default.fileExists(atPath: trashedLocation.path) { return [action] }
            }
        case .move(let source, let destination, let textsBefore):
            let outcome = await move(destination, to: source, givingBack: textsBefore)
            // Refused for whatever reason, or left to the question about links, which can be dismissed: the item is still
            // where the action put it. One that has gone meanwhile has nothing left to undo.
            if outcome != .moved, isInVault(destination) { return [action] }
        case .batch(let actions):
            var actionsToTryAgain: [FileUndoAction] = []
            for member in actions.reversed() {
                actionsToTryAgain.insert(contentsOf: await reverse(member, listing: &itemsPutBack), at: 0)
            }
            return actionsToTryAgain
        case .placeChange(let path, let previousPlace, let place):
            await setPlace(previousPlace, movedFrom: place, ofNoteAt: path)
        case .newNote(let path):
            await takeBackNewNote(at: path)
        case .bookmarkRemoval(let removed, let place):
            await updateBookmarks { bookmarks in bookmarks.putBack(removed, at: place) }
        case .pictureRemoval(let removed):
            _ = await putBack(removed)
        }
        return []
    }

    /// Files are back from the trash: a tab that kept text typed while its file was being deleted saves it now. The folder's
    /// watch does not always report a file that went and came back, and the tab then went on asking to save a copy.
    private func tellOpenTabsOfReturn(of files: [VaultPath]) async {
        let returnedFiles = Set(files)
        for session in openNotesOfEveryWindow(among: returnedFiles) { await session.takeInWriteMadeByGraphite() }
        await checkOpenDocumentsForExternalChanges(limitedTo: returnedFiles)
    }

    /// The link "Copy Link" puts on the pasteboard: the file as a note would link to it, in the vault's own link format,
    /// without the `!` that embeds a picture or a PDF.
    func linkToCopy(for path: VaultPath) async -> String {
        let text = await linkText(for: path, in: path)
        return text.hasPrefix("!") ? String(text.dropFirst()) : text
    }
}
