/**
 * File: WorkspaceRecordingRecovery.swift
 * --------------------------------------
 * Layer: UI
 * Description: Recordings Graphite did not finish, offered back when their vault is open.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 01/11/2026
 */

import Foundation
import GraphiteCore

/// Recordings Graphite did not finish, offered back when their vault is open.
extension WorkspaceModel {
    /// Unfinished recordings that belong to the open vault, or to no known vault.
    func recordingsToRecover() -> [RecoverableRecording] {
        let knownVaults = Set(vaultLibrary.vaults.map(\.id))
        return recording.unfinishedRecordings().filter { unfinished in
            guard let vaultIdentifier = unfinished.manifest?.vaultIdentifier, knownVaults.contains(vaultIdentifier) else { return true }
            return vaultIdentifier == currentVaultIdentifier
        }
    }

    /// The window is closing: a recording it runs is stopped and saved with its embed, as Stop and Save does, since the
    /// window held the only control that could stop it.
    func saveRecordingBeforeWindowCloses() async {
        guard recording.state.isActive else { return }
        let earlierRecording = recording.lastCompletedURL
        await recording.stopAndSave()
        guard let location = recording.lastCompletedURL, location != earlierRecording else { return }
        await recordingDidFinish(at: location)
    }

    /// Looks for unfinished recordings, as after the app stopped while recording.
    func checkForUnfinishedRecordings() {
        // Another window's recording in progress is not unfinished.
        guard store != nil, !isRecordingInAnyWindow else { return }
        recordingRecoveryOffer = recordingsToRecover().first { unfinished in !recordingsNotOfferedAgain.contains(unfinished.id) }
    }

    /// Saves an unfinished recording where it was meant to go, beside anything already
    /// there, or in the attachment folder when that is unknown.
    func recover(_ unfinished: RecoverableRecording) async {
        guard let store, let root = folderAccess?.root else { return }
        do {
            let intended = unfinished.destination
            let directory = intended?.parent ?? newFileDirectory(nil)
            let stem = intended?.stem ?? "Recovered recording " + unfinished.startedAt.formatted(.iso8601.year().month().day().dateSeparator(.dash))
            try await store.createDirectory(directory)
            let path = try await store.uniquePath(directory: directory, stem: stem, extension: unfinished.kind.fileExtension)
            try await recording.recover(unfinished, to: try path.url(in: root))
            refreshIndex(for: [path])
            await open(path)
            await showInListings(path)
        } catch {
            errorMessage.report(error)
            recordingsNotOfferedAgain.insert(unfinished.id)
        }
        checkForUnfinishedRecordings()
    }

    func discard(_ unfinished: RecoverableRecording) {
        do { try RecordingRecoveryFolder.remove(unfinished) } catch { errorMessage.report(error) }
        checkForUnfinishedRecordings()
    }
}
