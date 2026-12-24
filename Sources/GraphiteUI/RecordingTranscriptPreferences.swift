/**
 * File: RecordingTranscriptPreferences.swift
 * ------------------------------------------
 * Layer: UI
 * Description: The device's choices for transcripts: whether one follows each recording, and the language spoken in them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import Observation

/// The settings of the Recording Transcripts core plugin on this device, shared by every window.
@MainActor @Observable
final class RecordingTranscriptPreferences {
    private static let transcribesAfterStopKey = "GraphiteTranscribesRecordingsAfterStop"
    private static let languageKey = "GraphiteRecordingTranscriptLanguage"

    /// Whether the transcript of a recording is written once it is stopped.
    var transcribesAfterStop: Bool {
        didSet { defaults.set(transcribesAfterStop, forKey: Self.transcribesAfterStopKey) }
    }

    /// The locale identifier of the language spoken in recordings; nil for the device's own.
    var language: String? {
        didSet { defaults.set(language, forKey: Self.languageKey) }
    }

    /// The first of the languages the person has set the device to.
    let deviceLanguage: String
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults, deviceLanguage: String = Locale.preferredLanguages.first ?? Locale.current.identifier) {
        self.defaults = defaults
        self.deviceLanguage = deviceLanguage
        transcribesAfterStop = defaults.bool(forKey: Self.transcribesAfterStopKey)
        language = defaults.string(forKey: Self.languageKey)
    }

    var wantedLanguage: String { language ?? deviceLanguage }
}
