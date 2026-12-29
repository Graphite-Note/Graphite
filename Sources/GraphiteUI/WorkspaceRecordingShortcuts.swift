/**
 * File: WorkspaceRecordingShortcuts.swift
 * ---------------------------------------
 * Layer: UI
 * Description: Starting a recording in a new or an existing note, and stopping it, as the shortcuts ask.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

extension WorkspaceModel {
    var recordingWindowCommands: RecordingWindowCommands {
        RecordingWindowCommands(start: { [weak self] request in
            guard let self else { throw RecordingShortcutFailure.noWindow }
            try await startRecordingNote(request)
        }, stop: { [weak self] in
            guard let self else { throw RecordingShortcutFailure.notRecording }
            return try await stopRecordingByShortcut()
        })
    }

    /// Whether the window records or a shortcut is about to: what a vault opens by itself must not take the note's place.
    var isStartingOrRecording: Bool { recording.state.isActive || processServices.openWindows.isRecordingShortcutStarting }

    /// Opens the request's note, or a new one, and records. The recording starts before the file beside the note is looked
    /// for, so nothing said meanwhile is lost; what was not found is said in the window, never aloud over the recording.
    func startRecordingNote(_ request: RecordingNoteRequest, kind: RecordingKind = .audio) async throws {
        guard folderAccess != nil, store != nil else { throw RecordingShortcutFailure.noVault }
        guard preferences.isEnabled(.audioRecorder) else { throw RecordingShortcutFailure.audioRecorderTurnedOff }
        guard !recording.state.isActive else { throw RecordingShortcutFailure.alreadyRecording(windowName: windowName) }
        guard recording.canStartRecording else { throw RecordingShortcutFailure.earlierRecordingNotSaved }
        // The view of a window that comes back on screen may tell of the last recording only now, which would go into this note.
        if let lastRecording = recording.lastCompletedURL { await recordingDidFinish(at: lastRecording) }
        var missingNames: [String] = []
        let (note, missingNote) = await openNoteToRecordIn(request)
        if let missingNote { missingNames.append(missingNote) }
        await startRecording(kind, in: note)
        // Asked now: opening the file beside the note can take long, and the recording may have been stopped by then.
        if !recording.state.isActive { throw whyNotStarted() }
        if let missingFile = await openBesideNote(request.file) { missingNames.append(missingFile) }
        guard !missingNames.isEmpty else { return }
        notice = missingNames.map { name in "“\(name)” is not in this vault." }.joined(separator: " ")
    }

    private func whyNotStarted() -> RecordingShortcutFailure {
        guard recording.accessProblem != nil else { return .notStarted(reason: recording.message ?? errorMessage) }
        return .microphoneUnavailable(reason: recording.message ?? "Graphite may not use the microphone.")
    }

    /// Opens the note the request names, else a new note, which takes the name asked for or the one of the note that is
    /// missing. A name already taken gets a number, as any new note's does.
    /// - Returns: The note, nil when none could be made, and the name asked for when the vault has no such note.
    private func openNoteToRecordIn(_ request: RecordingNoteRequest) async -> (note: VaultPath?, missingName: String?) {
        let wantedNote = Self.givenText(request.note)
        if let wantedNote, let path = await resolveLink(wantedNote, from: .root), DocumentKind(path: path) == .markdown,
           await open(path) != nil { return (path, nil) }
        let name = Self.givenText(request.name) ?? wantedNote.flatMap { note in note.split(separator: "/").last.map(String.init) }
        let safeName = name.map(EventNote.fileSafeTitle) ?? NewNoteNaming.untitledName
        // A name no file can have: the words are worth more than the name.
        let directory = directoryForFilesAskedForFromOutside
        var note = await createNote(named: safeName, in: directory)
        if note == nil, safeName != NewNoteNaming.untitledName { note = await createNote(named: NewNoteNaming.untitledName, in: directory) }
        return (note, wantedNote)
    }

    /// Opens the file on the other side of the split; the note keeps the keyboard. A phone shows one file at a time, so there
    /// the note stays.
    /// - Returns: The file's name when it is not in the vault.
    private func openBesideNote(_ file: String?) async -> String? {
        guard let file = Self.givenText(file) else { return nil }
        guard let path = await resolveLink(file, from: selection ?? .root) else { return file }
        guard SettingsDevice.current != .phone, path != selection else { return nil }
        let sideOfNote = layout.focusedGroupID
        await open(path, placement: .otherGroup)
        if layout.groups.contains(where: { group in group.id == sideOfNote }) { focusGroup(sideOfNote) }
        return nil
    }

    private static func givenText(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Stops the recording and waits until it is a file of the vault and its note, with the embed, is saved: Graphite may be
    /// in the background, where the note's editor takes nothing in and the system may stop Graphite once this returns.
    /// - Returns: The file's name.
    func stopRecordingByShortcut() async throws -> String {
        guard recording.state.isActive else { throw RecordingShortcutFailure.notRecording }
        guard recording.state != .requestingPermission else {
            recording.cancelStart()
            throw RecordingShortcutFailure.startCancelled
        }
        let session = recordingOrigin.note.flatMap { note in openMarkdownSession(at: note) }
        let earlierRecording = recording.lastCompletedURL
        await recording.stopAndSave()
        guard let saved = recording.lastCompletedURL, saved != earlierRecording else { throw RecordingShortcutFailure.notSaved }
        // The window's view reports the recording as well, but only once it is on screen again.
        await recordingDidFinish(at: saved)
        do { try await session?.save() } catch { errorMessage.report(error) }
        return saved.lastPathComponent
    }
}
