/**
 * File: MoveMessages.swift
 * ------------------------
 * Layer: UI
 * Description: What the window says after a move: links not updated, and changes made while a file moved.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import GraphiteCore

enum MoveMessages {
    /// The notes shown by name in the message; a folder move can leave many more.
    private static let maximumListedNotesNotUpdated = 20

    /// Which notes kept their old links.
    /// - Parameter reasons: Why each note was not updated, as `VaultFileOperations` gave it.
    static func notesNotUpdated(_ reasons: [VaultPath: String], movedItemName: String) -> String {
        let notes = reasons.keys.sorted()
        var listedNotes = notes.prefix(maximumListedNotesNotUpdated).map { note in
            "“\(note.name)” (\(reasons[note] ?? "it could not be updated"))"
        }
        if notes.count > maximumListedNotesNotUpdated { listedNotes.append("\(notes.count - maximumListedNotesNotUpdated) more") }
        let noteCount = notes.count == 1 ? "1 note" : "\(notes.count) notes"
        return "“\(movedItemName)” was moved, but the links to it in \(noteCount) were not updated: " + listedNotes.joined(separator: "; ") + "."
    }

    /// Notes in the cloud could not be looked at. A notice, not an alert: a vault with
    /// many such notes would otherwise stop the work at every rename.
    static func notesNotChecked(_ notes: [VaultPath], movedItemName: String) -> String {
        let noteCount = notes.count == 1 ? "1 note is" : "\(notes.count.formatted()) notes are"
        return "\(noteCount) in the cloud and not on this device, so links to “\(movedItemName)” in them could not be updated. "
            + "They may still name it as it was."
    }

    /// Links were changed in a vault whose settings ask first, but the question would have gone with the vault, and left as
    /// they were the links would no longer lead anywhere.
    static func linksUpdatedUnasked(renaming path: VaultPath, to destination: VaultPath, inVaultNamed vaultName: String) -> String {
        "“\(path.name)” in “\(vaultName)” is now “\(destination.name)”, and the links to it were updated."
    }

    /// Changes made to a file as it moved are in a copy beside it.
    static func savedSeparately(fileName: String, copyName: String) -> String {
        "“\(fileName)” changed while it moved, so the changes made meanwhile were saved separately as “\(copyName)”."
    }

    static func notSaved(fileName: String, error: any Error) -> String {
        "The changes made to “\(fileName)” while it moved could not be saved. " + error.localizedDescription
    }
}
