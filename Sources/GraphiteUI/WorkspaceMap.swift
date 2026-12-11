/**
 * File: WorkspaceMap.swift
 * ------------------------
 * Layer: UI
 * Description: The notes the map places, kept until the vault's files, links or properties change, and the icon
 *              chosen for one of them on the map.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.6
 * Date: 11/12/2026
 */

import Foundation
import GraphiteCore

/// The Map View core plugin.
extension WorkspaceModel {
    /// The notes the map places, read again after a change of the vault's files, links or properties, or the vault's
    /// map plugins name other properties.
    func placedNotes() async -> [PlacedNote]? {
        guard let index, let root = folderAccess?.root else { return nil }
        let version = structureVersion
        let propertyNames = await Task.detached(priority: .userInitiated) { PlacedNote.propertyNames(vaultRoot: root) }.value
        if let placedNotesCache, placedNotesCache.index == ObjectIdentifier(index), placedNotesCache.structureVersion == version,
           placedNotesCache.propertyNames == propertyNames {
            return placedNotesCache.notes
        }
        do {
            let notes = try await index.placedNotes(propertyNames: propertyNames)
            // Notes of a vault left during the query are neither kept nor shown.
            guard self.index === index else { return nil }
            placedNotesCache = (ObjectIdentifier(index), version, propertyNames, notes)
            return notes
        } catch {
            if self.index === index { errorMessage.report(error) }
            return nil
        }
    }

    /// Writes `icon` into the note's `icon` property, or removes the property, as More › Icon… does for the open
    /// note: through the note's editor when it is open, so the change can be undone there, else into its file only if
    /// it did not change since it was read. The map draws the icon once the index has taken the note in.
    func setIcon(_ icon: NoteIcon?, ofNoteAt path: VaultPath) async {
        if let session = openMarkdownSession(at: path) {
            do {
                try session.setIcon(icon)
                // An editor applies the edit on its next update and autosaves it like typing; without one, the text
                // has already changed.
                if !session.isEditorAttached { try await session.save() }
            } catch { errorMessage.report(error) }
            return
        }
        guard let store else { return }
        do {
            let snapshot = try await store.read(path, maximumBytes: MarkdownSession.maximumEditableBytes)
            // Decoded and written back as a note is, keeping a byte order mark the file has.
            guard let decoded = NoteTextEncoding.decode(snapshot.data) else {
                errorMessage = "“\(path.stem)” is not UTF-8 text, so Graphite can't give it an icon."
                return
            }
            guard let edit = try NoteIconEditing.edit(setting: icon, in: decoded.text, selection: NSRange(location: 0, length: 0)) else { return }
            let editedText = (decoded.text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
            _ = try await store.save(NoteTextEncoding.encode(editedText, hasByteOrderMark: decoded.hasByteOrderMark), at: path,
                                     expecting: .revision(snapshot.revision))
            refreshIndex(for: [path])
        } catch { errorMessage.report(error) }
    }
}
