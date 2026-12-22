/**
 * File: WorkspaceFileUndo.swift
 * -----------------------------
 * Layer: UI
 * Description: Taking back the last deletion, move, rename or batch of them in the file list, and a marker dragged on
 *              the vault's map, deleting at once or asking first by `FileDeletionPolicy`, and the link a file's menu copies.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 21/12/2026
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
        if deletionAsksFirst(undoIsVisible: undoIsVisible) { pendingDeletion = path } else { await delete(path) }
    }

    /// Offers Undo for a deletion that went to a trash Graphite can move the item back from. Where the system's trash is out
    /// of reach (iCloud Drive's, a file provider's), nothing claims an undo: a notice says where the item is.
    func offerUndoOfDeletion(of path: VaultPath, removedFiles: [VaultPath], outcome: DeletionOutcome, trashedLocation: URL?) {
        if let trashedLocation {
            fileUndo.present(.deletion(path: path, removedFiles: removedFiles, trashedLocation: trashedLocation))
        } else if outcome == .movedToSystemTrash {
            notice = "“\(path.name)” is in the Trash, which Graphite cannot undo from on this storage. Recover it in the Files app, under Recently Deleted."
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
            try await saveOpenDocuments()
            let text = try await store.read(path).data
            if text.isEmpty { await delete(path) } else { pendingDeletion = path }
        } catch { errorMessage.report(error) }
    }

    /// Takes the last deletion, move, rename or batch back, from the bar's Undo or the window's. The bar goes once it is
    /// done; a failure is reported as any file action's is.
    func undoLastFileAction() async {
        await undoLastAction(of: fileUndo)
    }

    /// Takes back the last action `undo` offers, such as the vault map's marker drag (its own `FileUndoModel`).
    func undoLastAction(of undo: FileUndoModel) async {
        guard let action = undo.lastAction else { return }
        undo.clear()
        undo.isUndoing = true
        defer { undo.isUndoing = false }
        let previousErrorMessage = errorMessage
        await reverse(action)
        if errorMessage == previousErrorMessage { commitFeedback.play() }
    }

    /// Takes one action back; a batch's actions, the last first.
    private func reverse(_ action: FileUndoAction) async {
        switch action {
        case .deletion(let path, let removedFiles, let trashedLocation):
            guard let store else { return }
            do {
                try await store.restore(path, fromTrash: trashedLocation)
                refreshIndex(for: removedFiles)
                await showInListings(path)
            } catch {
                // Never claimed as undone: the item is still in the trash, which this storage may not let Graphite reach.
                errorMessage = "“\(path.name)” could not be put back from the trash, so it is still there. Recover it from Recently Deleted in the Files app."
            }
        case .move(let source, let destination):
            await move(destination, to: source)
        case .batch(let actions):
            for member in actions.reversed() { await reverse(member) }
        case .placeChange(let path, let previousPlace, _):
            await setPlace(previousPlace, ofNoteAt: path)
        case .newNote(let path):
            await takeBackNewNote(at: path)
        }
    }

    /// The link "Copy Link" puts on the pasteboard: the file as a note would link to it, in the vault's own link format,
    /// without the `!` that embeds a picture or a PDF.
    func linkToCopy(for path: VaultPath) async -> String {
        let text = await linkText(for: path, in: path)
        return text.hasPrefix("!") ? String(text.dropFirst()) : text
    }
}
