/**
 * File: WorkspaceRecording.swift
 * ------------------------------
 * Layer: UI
 * Description: Starts a recording for the note in front, saves one again that could not be saved, and takes in a
 *              finished one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

extension WorkspaceModel {
    /// Records into the attachment folder of the current note, like Obsidian's recorder:
    /// audio as `.m4a`, video as `.mp4`, both under the same name.
    /// - Parameter chosenNote: The note it belongs to; nil for the one in front.
    func startRecording(_ kind: RecordingKind = .audio, in chosenNote: VaultPath? = nil) async {
        guard let store, let folderAccess else { return }
        // A recording that could not be saved is waiting; starting would not record, and the
        // note it will be embedded in must stay the one it was started from.
        guard recording.canStartRecording else { return }
        if let recordingWindow = processServices.openWindows.windowRecording(besides: openWindow) {
            errorMessage = OtherWindowActivity.recording(windowName: recordingWindow.name()).errorDescription
            return
        }
        do {
            // During a lecture or meeting of the person's calendars the recording is named after it, and goes with the
            // event's note when no note is open (Docs/Calendar-and-reminders-todo.md).
            let event = await eventUnderWayWithoutAsking(at: .now)
            // A note under the library is not the one recorded for: nothing on screen would say the recording goes into it.
            var notePath = chosenNote ?? noteInFront?.path
            if notePath == nil, let event { notePath = await existingEventNotePath(for: event) }
            let directory = try await recordingDirectory(note: notePath, store: store)
            try await store.createDirectory(directory)
            let stem = event.map { event in EventNote.fileSafeTitle(event.displayTitle) } ?? (chosenNote ?? fileInFront)?.stem ?? title
            let path = try await store.uniquePath(directory: directory, stem: "\(stem) Recording \(Self.recordingTimestamp())", extension: kind.fileExtension)
            // Another start came first meanwhile: the note and the vault stay that one's.
            guard recording.canStartRecording else { return }
            recordingOrigin.begin(note: notePath, vaultIdentifier: currentVaultIdentifier, access: folderAccess)
            let destination = try path.url(in: folderAccess.root)
            let manifest = RecordingRecoveryManifest(vaultIdentifier: currentVaultIdentifier, destinationPath: path.rawValue,
                                                     notePath: notePath?.rawValue, startedAt: .now)
            // The vault's presenter, so saving the recording is not reported back as a change by another app.
            switch kind {
            case .audio:
                await recording.start(destination: destination, manifest: manifest, filePresenter: monitor)
            case .video:
                showsRecordingPreview = true
                await recording.startVideo(destination: destination, manifest: manifest, camera: preferences.recordingCamera, filePresenter: monitor)
            }
        } catch { errorMessage.report(error) }
    }

    /// Where a recording goes: the note's attachment folder, as Obsidian's recorder does,
    /// or the current folder when no note is open.
    private func recordingDirectory(note notePath: VaultPath?, store: VaultStore) async throws -> VaultPath {
        guard let notePath else { return currentDirectory }
        return try resolver.directory(for: try await store.settings().attachmentLocation, note: notePath)
    }

    /// Saves a recording that could not be saved into the vault again. Its destination is
    /// worked out afresh, as when it started, since the folder it was going to may have
    /// been renamed or its name taken meanwhile. A recording from a vault that is no longer
    /// open is saved where it was going, unless that vault's folder was moved: it is then kept
    /// until the vault is open again.
    func retryRecordingPublication() async {
        if let destination = await freshRecordingDestination() {
            await recording.retryPublication(to: destination, filePresenter: monitor)
        } else {
            await recording.retryPublication()
            if recording.state == .failed, let vaultFolder = recordingOrigin.vault?.access.root, !FileManager.default.fileExists(atPath: vaultFolder.path) {
                errorMessage = "The folder of the vault “\(vaultFolder.lastPathComponent)” is no longer where it was. "
                    + "The recording is kept in Graphite on this device. Open that vault from the vault list, then choose Try Saving Again."
            }
        }
    }

    private func freshRecordingDestination() async -> URL? {
        // Only a recording going into the open vault gets a new place: its path names that vault, or the vault's
        // identifier once the folder was moved, which left the recording trying the old place until a relaunch.
        guard let store, let folderAccess, let originalDestination = recording.destination else { return nil }
        guard recordingOrigin.isOfVault(currentVaultIdentifier) || vaultPath(for: originalDestination) != nil else { return nil }
        let stem = originalDestination.deletingPathExtension().lastPathComponent
        do {
            let directory = try await recordingDirectory(note: recordingOrigin.note, store: store)
            try await store.createDirectory(directory)
            let path = try await store.uniquePath(directory: directory, stem: stem, extension: originalDestination.pathExtension)
            return try path.url(in: folderAccess.root)
        } catch {
            return nil
        }
    }

    /// Called when a recording file has been published into the vault. It is told once or twice of each:
    /// a window that saved one in the background tells of it again once its view is on screen, when another recording may be
    /// running, whose note and vault are not touched.
    func recordingDidFinish(at location: URL) async {
        await finishedRecordingWork.once(for: location) { beginTakingIn(finishedRecordingAt: location) }
    }

    /// Embeds the recording in the note it was started from, and links what was written while it ran.
    private func beginTakingIn(finishedRecordingAt location: URL) -> Task<Void, Never> {
        let notePath = recordingOrigin.note
        // The vault it was recorded for, unless its folder was moved and is open again where it is now.
        let vaultRoot = vaultPath(for: location) == nil ? recordingOrigin.vault?.access.root : folderAccess?.root
        let manifest = recording.lastCompletedURL == location ? recording.lastCompletedManifest : nil
        recordingOrigin.end()
        return Task {
            await takeIn(finishedRecordingAt: location, of: notePath)
            if let vaultRoot { await linkWriting(recordedIn: location, manifest: manifest, vaultRoot: vaultRoot) }
        }
    }
}
