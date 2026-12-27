/**
 * File: WorkspaceMap.swift
 * ------------------------
 * Layer: UI
 * Description: The notes the map places, kept until the vault's files, links or properties change, the icon and the
 *              place chosen for one of them on the map, a marker dragged to another place with its Undo, Show on Map,
 *              and a note made from a pin.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.11
 * Date: 27/12/2026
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

    /// Show on Map: opens the map view centred on a note, which offers Pick on Map for it when it has no place.
    func showOnMap(_ path: VaultPath) {
        mapFocusPath = path
        isMapPresented = true
    }

    /// The properties this vault places notes by (`PlacedNote.propertyNames`), read off the main thread.
    func placePropertyNames() async -> [String] {
        guard let root = folderAccess?.root else { return PlacedNote.defaultPropertyNames }
        return await Task.detached(priority: .userInitiated) { PlacedNote.propertyNames(vaultRoot: root) }.value
    }

    /// Writes `icon` into the note's `icon` property, or removes the property, as More › Icon… does for the open
    /// note: through the note's editor when it is open, so the change can be undone there, else into its file only if
    /// it did not change since it was read. The map draws the icon once the index has it.
    func setIcon(_ icon: NoteIcon?, ofNoteAt path: VaultPath) async {
        _ = await editFrontmatter(ofNoteAt: path, purpose: "give it an icon") { text, selection, declaredTypes in
            try NoteIconEditing.edit(setting: icon, in: text, selection: selection, declaredTypes: declaredTypes)
        }
    }

    /// Writes `coordinate` into the note's place property (`NotePlaceEditing`), as Move Pin and Place This Note do: through
    /// the note's editor when it is open, else revision-checked. The map moves the marker once the index has it. Of a note
    /// with several places only the one at `previousPlace` moves.
    /// - Returns: Whether the place was written; a failure is reported.
    @discardableResult func setPlace(_ coordinate: BaseCoordinate, movedFrom previousPlace: BaseCoordinate? = nil, ofNoteAt path: VaultPath) async -> Bool {
        let propertyNames = await placePropertyNames()
        return await editFrontmatter(ofNoteAt: path, purpose: "give it a place") { text, selection, declaredTypes in
            try NotePlaceEditing.edit(setting: coordinate, movedFrom: previousPlace, in: text, placePropertyNames: propertyNames, selection: selection,
                                      declaredTypes: declaredTypes)
        }
    }

    /// A note's marker was dragged on the vault's map: writes the new place (`setPlace`) and offers to take it back with
    /// `undo`, the map's Undo bar and its window's Undo. Returns whether the place was written.
    func movePlace(ofNoteAt path: VaultPath, from previousPlace: BaseCoordinate, to place: BaseCoordinate, undo: FileUndoModel) async -> Bool {
        guard await setPlace(place, movedFrom: previousPlace, ofNoteAt: path) else { return false }
        undo.present(.placeChange(path: path, from: previousPlace, to: place))
        return true
    }

    /// Makes a note named `name` ("Untitled" when empty, numbered when taken) in the vault's folder for new notes, with
    /// `coordinate` in its place property, and opens it, as a pin dropped on the map asks. Returns why it was not made.
    func createNote(named name: String, placedAt coordinate: BaseCoordinate) async -> String? {
        guard let store else { return "No vault is open." }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = trimmedName.isEmpty ? NewNoteNaming.untitledName : trimmedName
        if let problem = FileNameRules.problem(with: stem, isNote: true) { return problem }
        let propertyNames = await placePropertyNames()
        do {
            let directory = newFileDirectory(nil)
            try await store.createDirectory(directory)
            let path = try await store.uniquePath(directory: directory, stem: stem, extension: "md")
            let text = NotePlaceEditing.newNoteText(placedAt: coordinate, placePropertyNames: propertyNames,
                                                    declaredTypes: await store.propertyTypes())
            _ = try await store.save(Data(text.utf8), at: path, expecting: .absent)
            refreshIndex(for: [path])
            await open(path)
            await showInListings(path)
            return nil
        } catch {
            var message: String?
            message.report(error)
            return message
        }
    }

    /// Applies the edit `makeEdit` gives for the note's text: through its open editor, so it can be undone there, else
    /// into its file only if it did not change since it was read. Returns whether the text changed.
    private func editFrontmatter(ofNoteAt path: VaultPath, purpose: String,
                                 makeEdit: (String, NSRange, [String: PropertyType]) throws -> MarkdownTextEdit?) async -> Bool {
        if let session = openNoteTakingChanges(at: path) {
            do {
                guard let edit = try makeEdit(session.text, session.selection, session.declaredPropertyTypes) else { return false }
                session.apply(edit)
                // An editor applies the edit on its next update and autosaves it like typing; without one, the text
                // has already changed.
                try await saveChange(in: session)
                return true
            } catch { errorMessage.report(error) }
            return false
        }
        guard let store else { return false }
        do {
            let snapshot = try await store.read(path, maximumBytes: MarkdownSession.maximumEditableBytes)
            // Decoded and written back as a note is, keeping a byte order mark the file has.
            guard let decoded = NoteTextEncoding.decode(snapshot.data) else {
                errorMessage = "“\(path.stem)” \(TextEncodingProblem.description(of: snapshot.data)), so Graphite can't \(purpose)."
                return false
            }
            guard let edit = try makeEdit(decoded.text, NSRange(location: 0, length: 0), [:]) else { return false }
            let editedText = (decoded.text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
            _ = try await store.save(NoteTextEncoding.encode(editedText, hasByteOrderMark: decoded.hasByteOrderMark), at: path,
                                     expecting: .revision(snapshot.revision))
            await filesSavedOutsideEditors([path]).value
            return true
        } catch { errorMessage.report(error) }
        return false
    }
}
