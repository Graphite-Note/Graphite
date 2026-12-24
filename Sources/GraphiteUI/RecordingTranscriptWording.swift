/**
 * File: RecordingTranscriptWording.swift
 * --------------------------------------
 * Layer: UI
 * Description: What transcripts say to the person: progress, the offer of a speech model, and why one was not written.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

enum RecordingTranscriptWording {
    static func languageName(_ language: String, in locale: Locale = .current) -> String {
        locale.localizedString(forIdentifier: language) ?? language
    }

    /// The line under the recording in the note, which says that no person wrote the text.
    static func introduction(language: String) -> String {
        "Transcript by on-device speech recognition in \(languageName(language)). Some words may be wrong."
    }

    static func title(of stage: RecordingTranscripts.Stage) -> String {
        switch stage {
        case .preparing, .transcribing: "Transcribing Recording"
        case .needsModel: "Speech Model Needed"
        case .downloading: "Downloading Speech Model"
        case .saved: "Transcript Saved"
        case .failed: "No Transcript"
        }
    }

    static func detail(of transcript: RecordingTranscripts.Transcript, waitingCount: Int = 0) -> String {
        let recordingName = transcript.request.recording.name
        switch transcript.stage {
        case .preparing, .transcribing, .downloading: return waitingCount == 0 ? recordingName : "\(recordingName), \(waitingCount) more after it"
        case .needsModel(let language): return modelOffer(language: language)
        case .saved(let note): return note.name
        case .failed(let failure): return message(for: failure)
        }
    }

    static func modelOffer(language: String) -> String {
        "\(languageName(language)) needs a speech model that is not on this device. The system downloads it from Apple; "
            + "the recording stays on this device."
    }

    /// A transcript that ended, in one line.
    static func summary(of stage: RecordingTranscripts.Stage, recording: VaultPath) -> String {
        switch stage {
        case .saved(let note): "The transcript of “\(recording.name)” was saved as “\(note.name)”."
        case .failed(let failure): "“\(recording.name)” was not transcribed. " + message(for: failure)
        case .preparing, .needsModel, .downloading, .transcribing: title(of: stage)
        }
    }

    static func message(for failure: RecordingTranscriptFailure) -> String {
        switch failure {
        case .transcriptionUnavailable: "This device can't transcribe speech."
        case .languageNotSupported(let language):
            "This device can't transcribe \(languageName(language)). Choose another language in Transcribe Recording or in Settings."
        case .modelNotInstalled(let language): "The speech model for \(languageName(language)) is no longer on this device. Try again to download it."
        case .noSpeech: "No speech was recognized. Check the language, then try again."
        case .noAudio: "The file has no sound."
        case .recordingUnreadable: "The recording can't be read. It may be damaged."
        case .recordingMissing: "The recording is no longer in the vault."
        case .recordingNotDownloaded: "The recording is in iCloud and could not be downloaded. Check the internet connection, then try again."
        case .other(let reason): reason
        }
    }
}
