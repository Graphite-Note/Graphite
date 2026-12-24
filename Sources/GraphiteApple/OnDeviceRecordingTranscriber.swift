/**
 * File: OnDeviceRecordingTranscriber.swift
 * ----------------------------------------
 * Layer: Apple
 * Description: Writes down a recording's words with the system's on-device speech recognition.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import AVFoundation
import Speech
import GraphiteCore

/// The system's on-device speech recognition (`SpeechAnalyzer`) run over a recording. `SpeechTranscriber` is made for long
/// recordings; dictation's model stands in for the languages and devices it does not know.
///
/// It runs at utility priority, so writing and recording come first, and keeps the model in memory only while it runs.
public struct OnDeviceRecordingTranscriber: RecordingTranscribing {
    public init() {}

    public func languages() async -> [String] {
        let transcribed = SpeechTranscriber.isAvailable ? await SpeechTranscriber.supportedLocales : []
        let dictated = await DictationTranscriber.supportedLocales
        return Set((transcribed + dictated).map(\.identifier)).sorted()
    }

    public func readiness(of language: String) async -> SpokenLanguageReadiness {
        guard let model = await SpeechModel.model(for: language) else { return .unsupported }
        return await model.readiness()
    }

    public func downloadModel(for language: String, reportProgress: @escaping @Sendable (Double) -> Void) async throws {
        guard let model = await SpeechModel.model(for: language) else { throw RecordingTranscribingError.languageNotSupported }
        try await model.reserve()
        // Nothing to install: the model came with another app's request.
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [model.module]) else { return }
        let observation = request.progress.observe(\.fractionCompleted) { progress, _ in reportProgress(progress.fractionCompleted) }
        defer { observation.invalidate() }
        try await withTaskCancellationHandler {
            try await request.downloadAndInstall()
        } onCancel: {
            request.progress.cancel()
        }
        try Task.checkCancellation()
    }

    public func phrases(in recording: URL, language: String, reportProgress: @escaping @Sendable (Double) -> Void) async throws -> [TimedSpeechPhrase] {
        guard let model = await SpeechModel.model(for: language) else { throw RecordingTranscribingError.languageNotSupported }
        // Asked again: the system may have removed the model since the language was chosen. Without it nothing is downloaded here.
        guard await model.readiness() == .ready else { throw RecordingTranscribingError.modelNotInstalled }
        try await model.reserve()
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [model.module]) else {
            throw RecordingTranscribingError.modelNotInstalled
        }
        let audio = try await RecordingAudioReader(recording: recording, format: format, reportProgress: reportProgress)
        let analyzer = SpeechAnalyzer(modules: [model.module], options: .init(priority: .utility, modelRetention: .whileInUse))
        do {
            let phrases = try await withTaskCancellationHandler {
                try await recognize(audio, with: model, analyzer: analyzer)
            } onCancel: {
                Task { await analyzer.cancelAndFinishNow() }
            }
            try Task.checkCancellation()
            guard await !audio.hasFailed else { throw RecordingTranscribingError.recordingUnreadable }
            return phrases
        } catch {
            await audio.stop()
            await analyzer.cancelAndFinishNow()
            throw Task.isCancelled ? CancellationError() : error
        }
    }

    private func recognize(_ audio: RecordingAudioReader, with model: SpeechModel, analyzer: SpeechAnalyzer) async throws -> [TimedSpeechPhrase] {
        try await withThrowingTaskGroup(of: [TimedSpeechPhrase]?.self) { group in
            group.addTask { try await model.recognizedPhrases() }
            group.addTask {
                // Asked for one buffer after another, as the model takes them.
                let buffers = AsyncStream(unfolding: { await audio.next() })
                if let end = try await analyzer.analyzeSequence(buffers) {
                    try await analyzer.finalizeAndFinish(through: end)
                } else {
                    await analyzer.cancelAndFinishNow() // No sound at all: the results end with nothing in them.
                }
                return nil
            }
            var phrases: [TimedSpeechPhrase] = []
            do {
                for try await recognized in group { if let recognized { phrases = recognized } }
            } catch {
                // The results end only with the analyzer, and the group waits for them.
                await analyzer.cancelAndFinishNow()
                throw error
            }
            return phrases
        }
    }
}

/// The recognizer of one language: the one for recordings where it knows the language, else dictation's.
private enum SpeechModel: Sendable {
    case transcriber(SpeechTranscriber, Locale)
    case dictation(DictationTranscriber, Locale)

    /// Nil when neither knows the language. `language` is one of `OnDeviceRecordingTranscriber.languages()`.
    static func model(for language: String) async -> SpeechModel? {
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocales.first(where: { locale in locale.identifier == language }) {
            return .transcriber(SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange]), locale)
        }
        guard let locale = await DictationTranscriber.supportedLocales.first(where: { locale in locale.identifier == language }) else { return nil }
        return .dictation(DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [],
                                               attributeOptions: [.audioTimeRange]), locale)
    }

    var module: any SpeechModule {
        switch self {
        case .transcriber(let transcriber, _): transcriber
        case .dictation(let transcriber, _): transcriber
        }
    }

    private var locale: Locale {
        switch self {
        case .transcriber(_, let locale), .dictation(_, let locale): locale
        }
    }

    /// The inventory calls an installed model `supported` until Graphite has reserved its language, so the installed
    /// languages are asked first.
    func readiness() async -> SpokenLanguageReadiness {
        let installed = switch self {
        case .transcriber: await SpeechTranscriber.installedLocales
        case .dictation: await DictationTranscriber.installedLocales
        }
        if installed.contains(where: { installedLocale in installedLocale.identifier == locale.identifier }) { return .ready }
        switch await AssetInventory.status(forModules: [module]) {
        case .installed: return .ready
        case .downloading: return .downloading
        case .supported: return .needsDownload
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }

    /// Keeps the language's model for Graphite. An app may keep a few; the first of them makes room.
    func reserve() async throws {
        let reserved = await AssetInventory.reservedLocales
        guard !reserved.contains(where: { reservedLocale in reservedLocale.identifier == locale.identifier }) else { return }
        if reserved.count >= AssetInventory.maximumReservedLocales, let earlierLocale = reserved.first {
            await AssetInventory.release(reservedLocale: earlierLocale)
        }
        try await AssetInventory.reserve(locale: locale)
    }

    func recognizedPhrases() async throws -> [TimedSpeechPhrase] {
        var phrases: [TimedSpeechPhrase] = []
        switch self {
        case .transcriber(let transcriber, _):
            for try await result in transcriber.results where result.isFinal {
                phrases.append(TimedSpeechPhrase(recognized: result.text, startSeconds: result.range.start.seconds, endSeconds: result.range.end.seconds))
            }
        case .dictation(let transcriber, _):
            for try await result in transcriber.results where result.isFinal {
                phrases.append(TimedSpeechPhrase(recognized: result.text, startSeconds: result.range.start.seconds, endSeconds: result.range.end.seconds))
            }
        }
        return phrases
    }
}

extension TimedSpeechPhrase {
    /// The parts of a result, each a run of its text with the time the recognizer gives it. A run without one, such as
    /// punctuation, belongs to the part before it.
    init(recognized text: AttributedString, startSeconds: Double, endSeconds: Double) {
        var parts: [TimedSpeechPart] = []
        for run in text.runs {
            let runText = String(text[run.range].characters)
            if let range = run.audioTimeRange {
                parts.append(TimedSpeechPart(text: runText, startSeconds: range.start.seconds, endSeconds: range.end.seconds))
            } else if parts.isEmpty {
                parts.append(TimedSpeechPart(text: runText, startSeconds: startSeconds, endSeconds: endSeconds))
            } else {
                parts[parts.count - 1].text += runText
            }
        }
        self.init(parts: parts)
    }
}
