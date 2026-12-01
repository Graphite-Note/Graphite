/**
 * File: FileUndo.swift
 * --------------------
 * Layer: UI
 * Description: What the file list can take back: a deletion (the item comes back from the trash) and a move or rename
 *              (the item goes back), the sentence that says it, and the offer that stays until the next action.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// One action of the file list that can be taken back.
enum FileUndoAction: Equatable {
    /// An item went to the trash; `removedFiles` are the files the index has to read again once it is back.
    case deletion(path: VaultPath, removedFiles: [VaultPath], trashedLocation: URL)
    /// An item was moved to another folder or renamed.
    case move(from: VaultPath, to: VaultPath)

    /// What the bar says, plainly, as Mail's bar says what was done. A note is named without `.md`, as the list names it.
    var message: String {
        switch self {
        case .deletion(let path, _, _):
            return "Deleted “\(Self.shownName(of: path))”"
        case .move(let source, let destination):
            if source.parent == destination.parent { return "Renamed “\(Self.shownName(of: source))” to “\(Self.shownName(of: destination))”" }
            let folderName = destination.parent.rawValue.isEmpty ? "the vault" : destination.parent.name
            return "Moved “\(Self.shownName(of: destination))” to \(folderName)"
        }
    }

    private static func shownName(of path: VaultPath) -> String {
        DocumentKind(path: path) == .markdown ? path.stem : path.name
    }
}

/// The offer to undo the last action. A new offer replaces the old one, and nothing else removes it but Undo and
/// leaving the vault: it has no timer, so a person who looks away does not miss it.
struct FileUndoOffer: Equatable, Identifiable {
    let id = UUID()
    let action: FileUndoAction
    var message: String { action.message }
}

@MainActor @Observable final class FileUndoModel {
    private(set) var offer: FileUndoOffer?
    /// Set while an undo runs, so that the move that takes a move back does not offer to undo itself.
    var isUndoing = false

    func present(_ action: FileUndoAction) {
        guard !isUndoing else { return }
        offer = FileUndoOffer(action: action)
    }

    func clear() { offer = nil }
}

/// Whether deleting asks first. A phone acts at once only when the request comes from the file list, where the Undo bar
/// is on screen, and the item can be taken back (the trash and the vault's own trash); it asks before deleting for good.
/// Every other entry point (the command palette, a note's menu) and the iPad and the Mac keep "Confirm file deletion"
/// as Obsidian has it, since the bar would not be seen there.
enum FileDeletionPolicy {
    static func asksFirst(method: DeletionMethod, confirmsDeletion: Bool, device: SettingsDevice, undoIsVisible: Bool) -> Bool {
        guard confirmsDeletion else { return false }
        return device != .phone || !undoIsVisible || method == .permanent
    }
}
