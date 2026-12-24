/**
 * File: WorkspaceRecordingTranscripts.swift
 * -----------------------------------------
 * Layer: UI
 * Description: What a window's vault does for transcripts: finding the recording, writing the note, and starting one after Stop.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

extension WorkspaceModel {
    /// The window's transcripts, for the views; nil while the Recording Transcripts core plugin is off.
    var shownRecordingTranscripts: RecordingTranscripts? {
        preferences.isEnabled(.recordingTranscripts) ? recordingTranscripts : nil
    }

    func makeRecordingTranscripts() -> RecordingTranscripts {
        RecordingTranscripts(transcriber: processServices.recordingTranscriber, preferences: processServices.recordingTranscriptPreferences,
                             vault: { [weak self] in self?.recordingTranscriptVault() },
                             announce: { [weak self] sentence in self?.notice = sentence })
    }

    /// The sheet's choices for a recording of the open vault.
    func makeRecordingTranscriptSetup(for recording: VaultPath) -> RecordingTranscriptSetup? {
        guard let store else { return nil }
        return RecordingTranscriptSetup(recording: recording, transcriber: processServices.recordingTranscriber,
                                        wantedLanguage: processServices.recordingTranscriptPreferences.wantedLanguage,
                                        fileExists: { path in (try? await store.regularFileExists(path)) ?? false }) // Unreadable: none is offered.
    }

    /// Transcribe Recording in the menus of a player; nil while the core plugin is off.
    var transcribeRecordingAction: TranscribeRecordingAction? {
        guard preferences.isEnabled(.recordingTranscripts) else { return nil }
        return TranscribeRecordingAction(providerIdentity: ObjectIdentifier(self)) { [weak self] location in
            guard let self, let path = vaultPath(for: location) else { return }
            recordingTranscripts.choosingRecording = path
        }
    }

    /// Starts the transcript of a recording that has just been saved, where the person has chosen that in Settings.
    func transcribeFinishedRecording(_ recording: VaultPath) {
        guard preferences.isEnabled(.recordingTranscripts), processServices.recordingTranscriptPreferences.transcribesAfterStop else { return }
        recordingTranscripts.transcribeFinished(recording)
    }

    private func recordingTranscriptVault() -> RecordingTranscriptVault? {
        guard let store, let root = folderAccess?.root else { return nil }
        return RecordingTranscriptVault(recordingLocation: { recording in
            guard let location = try? recording.url(in: root) else { return nil } // Outside the vault: not one of its recordings.
            try await EmbeddedMediaDownload.makeLocalUnlessCancelled(location)
            guard (try? await store.regularFileExists(recording)) == true else { return nil } // Unreadable: as gone.
            guard !EmbeddedMediaDownload.isNotDownloaded(location) else { throw RecordingTranscriptProblem(.recordingNotDownloaded) }
            return location
        }, save: { [weak self] recording, language, paragraphs in
            guard let self else { throw CancellationError() }
            return try await saveTranscript(of: recording, language: language, paragraphs: paragraphs, in: store)
        })
    }

    /// Writes the transcript's note beside the recording, under a name nothing has.
    private func saveTranscript(of recording: VaultPath, language: String, paragraphs: [TranscriptParagraph], in store: VaultStore) async throws -> VaultPath {
        let settings = try await store.settings()
        let stem = RecordingTranscriptNote.stem(forRecording: recording)
        var note = try await store.uniquePath(directory: recording.parent, stem: stem, extension: "md")
        let transcript = RecordingTranscriptNote(recordingEmbed: await embed(for: recording, in: note, settings: settings),
                                           recordingLinkTarget: await linkTarget(for: recording, from: note, isForWikilink: settings.usesWikilinks),
                                           introduction: RecordingTranscriptWording.introduction(language: language), usesWikilinks: settings.usesWikilinks)
        let contents = await Self.contents(of: transcript, paragraphs: paragraphs)
        // The last moment to cancel: from here the note is written.
        try Task.checkCancellation()
        do {
            _ = try await store.save(contents, at: note, expecting: .absent)
        } catch GraphiteError.conflict {
            // Another device's file took the name in between. The words of a long recording are not thrown away for that.
            note = try await store.uniquePath(directory: recording.parent, stem: stem, extension: "md")
            _ = try await store.save(contents, at: note, expecting: .absent)
        }
        refreshIndex(for: [note])
        await showInListings(note)
        return note
    }

    /// The note's bytes, made off the main actor.
    @concurrent
    nonisolated private static func contents(of transcript: RecordingTranscriptNote, paragraphs: [TranscriptParagraph]) async -> Data {
        Data(transcript.markdown(of: paragraphs).utf8)
    }
}
