/**
 * File: WorkspacePropertyRenaming.swift
 * -------------------------------------
 * Layer: UI
 * Description: Writes the new name of a property into the notes that have it: an open note through its editor, the others in
 *              their files, a group at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// The files of a group are read under one file coordination, and the drive's cache is emptied once after they are written.
    static var notesRenamedTogether: Int { 32 }

    /// The open note whose text is the one to change. Another vault may have opened meanwhile: its open note of the same path
    /// is another note, and this vault's notes, saved before they closed, are then written in their files.
    private func openNoteToRename(at path: VaultPath, of store: VaultStore) -> MarkdownSession? {
        guard self.store === store else { return nil }
        return openNoteTakingChanges(at: path) ?? openNotesOfEveryWindow(at: path).first { note in !note.hasExternalConflict }
    }

    /// Renames the property in the files of those of `group` that are closed and on this device.
    /// - Returns: Whether each had it, or why it stays as it was. One missing here is renamed alone.
    func renameProperty(_ key: String, to newName: String, inFilesAmong group: [VaultPath],
                        of store: VaultStore) async -> [VaultPath: Result<Bool, any Error>] {
        let closedNotes = group.filter { path in openNoteToRename(at: path, of: store) == nil }
        let changes = await Self.propertyRenamings(key, to: newName, inFilesHereAmong: closedNotes, of: store)
        var outcomes: [VaultPath: Result<Bool, any Error>] = [:]
        var saves: [(data: Data, path: VaultPath, expecting: WriteExpectation)] = []
        // One opened since is changed in its editor.
        for (path, change) in changes where openNoteToRename(at: path, of: store) == nil {
            switch change {
            case .success(let change?): saves.append((change.data, path, .revision(change.revision)))
            case .success(nil): outcomes[path] = .success(false)
            case .failure(let error): outcomes[path] = .failure(error)
            }
        }
        for (save, result) in zip(saves, await store.saveTogether(saves)) {
            outcomes[save.path] = result.map { _ in true }
            // One opened since, whose tab read it before, goes on with the new name.
            if case .success = result, self.store === store { await openNotesOfEveryWindow(at: save.path).first?.takeInWriteMadeByGraphite() }
        }
        return outcomes
    }

    /// The new bytes of each note file on this device, nil for one without the property. Those only in the cloud are left
    /// out: a coordination of several files must not wait for downloads.
    @concurrent nonisolated private static func propertyRenamings(_ key: String, to newName: String, inFilesHereAmong notes: [VaultPath],
                                                                  of store: VaultStore) async
        -> [(path: VaultPath, change: Result<PropertyRenamingOfFile?, any Error>)] {
        let notesHere = notes.filter { path in !store.isOnlyInTheCloud(path) }
        return zip(notesHere, await store.readTogether(notesHere, maximumBytes: MarkdownSession.maximumEditableBytes)).map { path, reading in
            (path, Result { try PropertyRenamingOfFile(renaming: key, to: newName, in: try reading.get()) })
        }
    }

    /// Renames the property in one note: through its editor when it is open, else in its file.
    /// - Returns: Whether the note had it.
    func renameProperty(_ key: String, to newName: String, inNoteAt path: VaultPath, of store: VaultStore) async throws -> Bool {
        if let session = openNoteToRename(at: path, of: store) {
            guard let edit = try PropertyRenaming.edit(renaming: key, to: newName, in: session.text, selection: session.selection) else { return false }
            session.apply(edit)
            // An editor applies the edit on its next update and autosaves it like
            // typing; without one, the text has already changed.
            try await saveChange(in: session)
            return true
        }
        let snapshot = try await store.read(path, maximumBytes: MarkdownSession.maximumEditableBytes)
        guard let change = try PropertyRenamingOfFile(renaming: key, to: newName, in: snapshot) else { return false }
        _ = try await store.save(change.data, at: path, expecting: .revision(change.revision))
        // One opened since, whose tab read it before, goes on with the new name.
        if self.store === store { await openNotesOfEveryWindow(at: path).first?.takeInWriteMadeByGraphite() }
        return true
    }
}

/// A note file with a property renamed, and the revision it was made from.
private struct PropertyRenamingOfFile {
    let data: Data
    let revision: FileRevision

    /// Nil when the note does not have the property.
    init?(renaming key: String, to newName: String, in snapshot: FileSnapshot) throws {
        // Decoded and written back as a note is, keeping a byte order mark the file has.
        guard let decoded = NoteTextEncoding.decode(snapshot.data) else { throw NoteTextEncoding.unreadableText(of: "It", snapshot.data) }
        guard let edit = try PropertyRenaming.edit(renaming: key, to: newName, in: decoded.text) else { return nil }
        let renamedText = (decoded.text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        data = NoteTextEncoding.encode(renamedText, hasByteOrderMark: decoded.hasByteOrderMark)
        revision = snapshot.revision
    }
}
