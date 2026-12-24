/**
 * File: RecordingTranscriptSetup.swift
 * ------------------------------------
 * Layer: UI
 * Description: What the Transcribe Recording sheet knows: the languages, whether the chosen one is ready, and an earlier transcript.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import Observation
import GraphiteApple
import GraphiteCore

/// The choices of the Transcribe Recording sheet. It asks the device what it can do and downloads nothing.
@MainActor @Observable
final class RecordingTranscriptSetup: Identifiable {
    let recording: VaultPath
    /// The languages the device can transcribe, by name; nil while they are read.
    private(set) var languages: [String]?
    /// The chosen language, one of `languages`; nil when none of them is the wanted one.
    var language: String? {
        didSet { if language != oldValue { readiness = nil } }
    }
    /// Whether the chosen language can be transcribed now; nil while it is read.
    private(set) var readiness: SpokenLanguageReadiness?
    /// A transcript written before, which stays as it is: the new one gets another name.
    private(set) var earlierTranscript: VaultPath?
    let wantedLanguage: String
    @ObservationIgnored private let transcriber: any RecordingTranscribing
    @ObservationIgnored private let fileExists: @MainActor (VaultPath) async -> Bool

    init(recording: VaultPath, transcriber: any RecordingTranscribing, wantedLanguage: String, fileExists: @escaping @MainActor (VaultPath) async -> Bool) {
        self.recording = recording
        self.transcriber = transcriber
        self.wantedLanguage = wantedLanguage
        self.fileExists = fileExists
    }

    func load() async {
        if let note = try? recording.parent.appending(RecordingTranscriptNote.stem(forRecording: recording) + ".md"), // No such name: no note.
           await fileExists(note) { earlierTranscript = note }
        guard languages == nil else { return }
        let available = await transcriber.languages()
        guard !Task.isCancelled else { return }
        languages = available.sorted { first, second in
            RecordingTranscriptWording.languageName(first).localizedStandardCompare(RecordingTranscriptWording.languageName(second)) == .orderedAscending
        }
        if language == nil { language = SpokenLanguageChoice.closest(to: wantedLanguage, among: available) }
    }

    func readReadiness() async {
        guard let language else { return }
        let answer = await transcriber.readiness(of: language)
        guard !Task.isCancelled, language == self.language else { return }
        readiness = answer
    }

    /// What Transcribe starts; nil while nothing can be started. A missing model is downloaded, as the button says.
    var request: RecordingTranscripts.Request? {
        guard let language, let readiness, readiness != .unsupported else { return nil }
        return RecordingTranscripts.Request(recording: recording, language: language, downloadsModel: readiness != .ready)
    }

    /// Why the wanted language is not chosen, or the chosen one cannot be transcribed.
    var problem: String? {
        guard let languages else { return nil }
        if languages.isEmpty { return RecordingTranscriptWording.message(for: .transcriptionUnavailable) }
        guard let language else {
            return "This device can't transcribe \(RecordingTranscriptWording.languageName(wantedLanguage)). Choose the language spoken in the recording."
        }
        return readiness == .unsupported ? RecordingTranscriptWording.message(for: .languageNotSupported(language)) : nil
    }
}
