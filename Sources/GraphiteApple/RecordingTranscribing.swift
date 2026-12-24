/**
 * File: RecordingTranscribing.swift
 * ---------------------------------
 * Layer: Apple
 * Description: What writes down the words of a recording on this device, and what it can answer.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// Whether a language can be transcribed now.
public enum SpokenLanguageReadiness: Equatable, Sendable {
    case ready
    /// The device can transcribe it once the system has downloaded the language's speech model.
    case needsDownload
    /// The system is downloading the model, for Graphite or for another app.
    case downloading
    /// This device cannot transcribe the language.
    case unsupported
}

public enum RecordingTranscribingError: Error, Equatable, Sendable {
    case languageNotSupported
    /// The language's speech model is not on the device, as when the system has removed it.
    case modelNotInstalled
    /// The file has no sound, as a video recorded without it.
    case noAudio
    case recordingUnreadable
}

/// Writes down the words of a recording on this device. Nothing of the recording leaves it.
///
/// Languages are locale identifiers, such as `en_US`. A cancelled task ends a call with `CancellationError`.
public protocol RecordingTranscribing: Sendable {
    /// The languages this device can transcribe, some of them only after a download. Empty when it can transcribe none.
    func languages() async -> [String]

    /// Whether the language can be transcribed now. Downloads nothing.
    func readiness(of language: String) async -> SpokenLanguageReadiness

    /// Has the system download the language's speech model. Called only once the person has asked for the download.
    /// - Parameter reportProgress: Told the part downloaded, from 0 to 1.
    func downloadModel(for language: String, reportProgress: @escaping @Sendable (Double) -> Void) async throws

    /// What was said in the recording or the video's sound, in order. Empty when no speech was recognized.
    /// - Parameter reportProgress: Told the part of the recording read, from 0 to 1.
    func phrases(in recording: URL, language: String, reportProgress: @escaping @Sendable (Double) -> Void) async throws -> [TimedSpeechPhrase]
}
