/**
 * File: RecordingTranscripts.swift
 * --------------------------------
 * Layer: UI
 * Description: The transcripts being written in a window: one recording at a time, with its progress, and the ones that wait.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import Foundation
import Observation
import GraphiteApple
import GraphiteCore

/// Why a transcript was not written (`RecordingTranscriptWording.message(for:)`).
enum RecordingTranscriptFailure: Equatable {
    /// The device can transcribe no language at all.
    case transcriptionUnavailable
    case languageNotSupported(String)
    /// The system removed the language's model after it was found ready.
    case modelNotInstalled(String)
    case noSpeech
    case noAudio
    case recordingUnreadable
    /// The recording was deleted meanwhile.
    case recordingMissing
    /// Only iCloud has the recording, and it did not arrive.
    case recordingNotDownloaded
    case other(String)
}

/// What the vault does for a transcript, taken when it is asked for, so it is written into the vault its recording is in.
struct RecordingTranscriptVault {
    /// The recording's file on this device, downloaded from iCloud first where only iCloud has it; nil when it is gone.
    /// Throws a `RecordingTranscriptProblem` when it could not be downloaded, and as soon as the transcript is cancelled.
    let recordingLocation: @MainActor (VaultPath) async throws -> URL?
    /// Writes the note beside the recording under a name nothing has, and returns its path.
    let save: @MainActor (_ recording: VaultPath, _ language: String, _ paragraphs: [TranscriptParagraph]) async throws -> VaultPath
}

/// Writes transcripts of a window's recordings (the Recording Transcripts core plugin). One runs at a time, at low priority,
/// and the others wait. A transcript that is cancelled or interrupted leaves no note, and can be asked for again. A missing
/// speech model is offered to the person and never downloaded unasked.
@MainActor @Observable
final class RecordingTranscripts {
    struct Request: Equatable {
        var recording: VaultPath
        /// The language chosen for this recording; nil for the one Settings names.
        var language: String?
        /// The person has agreed to the download of the language's model.
        var downloadsModel = false
    }

    enum Stage: Equatable {
        case preparing
        /// Waits for the person to have the language's model downloaded, or not.
        case needsModel(language: String)
        case downloading(part: Double)
        case transcribing(part: Double)
        case saved(VaultPath)
        case failed(RecordingTranscriptFailure)

        /// The stage without its progress or its note: what the card changes its shape for.
        enum Kind: Equatable {
            case preparing, needsModel, downloading, transcribing, saved, failed
        }

        var kind: Kind {
            switch self {
            case .preparing: .preparing
            case .needsModel: .needsModel
            case .downloading: .downloading
            case .transcribing: .transcribing
            case .saved: .saved
            case .failed: .failed
            }
        }

        var isWorking: Bool {
            switch self {
            case .preparing, .downloading, .transcribing: true
            case .needsModel, .saved, .failed: false
            }
        }

        /// Whether the person is asked something first.
        var isOffer: Bool {
            if case .needsModel = self { true } else { false }
        }
    }

    /// The transcript the window shows: being written, offered, or ended and not yet dismissed.
    struct Transcript: Equatable {
        fileprivate(set) var request: Request
        fileprivate(set) var stage: Stage
    }

    private(set) var current: Transcript?
    private(set) var waiting: [Request] = []
    /// The recording the Transcribe Recording sheet is open for.
    var choosingRecording: VaultPath?

    let transcriber: any RecordingTranscribing
    let preferences: RecordingTranscriptPreferences
    @ObservationIgnored private let vault: @MainActor () -> RecordingTranscriptVault?
    /// Tells of a transcript that ended while another one waited, whose card takes its place.
    @ObservationIgnored private let announce: @MainActor (String) -> Void
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var lastFinishedRecording: VaultPath?
    /// Names the run `current` belongs to, so what a cancelled one still reports is not shown.
    @ObservationIgnored private var runIdentifier = UUID()

    init(transcriber: any RecordingTranscribing, preferences: RecordingTranscriptPreferences, vault: @escaping @MainActor () -> RecordingTranscriptVault?,
         announce: @escaping @MainActor (String) -> Void) {
        self.transcriber = transcriber
        self.preferences = preferences
        self.vault = vault
        self.announce = announce
    }

    var isWorking: Bool { current?.stage.isWorking == true }

    /// Writes the transcript of a recording now, or once the ones asked for before have ended, one whose model is offered
    /// included. A recording that is being transcribed or waits already is not taken twice.
    func transcribe(_ request: Request) {
        if let current, current.stage.isWorking || (current.stage.isOffer && current.request.recording != request.recording) {
            let isKnown = ([current.request] + waiting).contains { known in known.recording == request.recording }
            if !isKnown { waiting.append(request) }
            return
        }
        begin(request)
    }

    /// Writes the transcript of a recording that was just saved, once: its window and the view in it may both report it.
    func transcribeFinished(_ recording: VaultPath) {
        guard recording != lastFinishedRecording else { return }
        lastFinishedRecording = recording
        transcribe(Request(recording: recording))
    }

    /// Downloads the offered model, then transcribes with it.
    func downloadModelAndTranscribe() {
        guard let current, case .needsModel(let language) = current.stage else { return }
        begin(Request(recording: current.request.recording, language: language, downloadsModel: true))
    }

    func tryAgain() {
        guard let current, case .failed = current.stage else { return }
        begin(current.request)
    }

    /// Stops the transcript being written, or takes the card of one that ended or waits for an answer away.
    func cancelOrDismiss() {
        runIdentifier = UUID()
        work?.cancel()
        current = nil
        beginNextWaiting()
    }

    /// Takes the card of a saved transcript away, as when another document is opened.
    func dismissSaved() {
        if case .saved? = current?.stage { cancelOrDismiss() }
    }

    /// Stops everything: the plugin was turned off, or the window or its vault closed.
    func stop() {
        waiting = []
        choosingRecording = nil
        cancelOrDismiss()
    }

    /// Keeps the recordings' places while files are moved or renamed.
    func followMove(from oldPath: VaultPath, to newPath: VaultPath) {
        func moved(_ path: VaultPath) -> VaultPath { (try? path.replacingPrefix(oldPath, with: newPath)) ?? path } // Not under it: unchanged.
        if var transcript = current {
            transcript.request.recording = moved(transcript.request.recording)
            if case .saved(let note) = transcript.stage { transcript.stage = .saved(moved(note)) }
            if transcript != current { current = transcript }
        }
        for position in waiting.indices { waiting[position].recording = moved(waiting[position].recording) }
    }

    // MARK: A run

    private func beginNextWaiting() {
        guard !waiting.isEmpty else { return }
        begin(waiting.removeFirst())
    }

    private func begin(_ request: Request) {
        guard let vault = vault() else { return }
        let identifier = UUID()
        let earlierWork = work
        runIdentifier = identifier
        current = Transcript(request: request, stage: .preparing)
        work = Task { [weak self] in
            // One recognizer at a time, a cancelled one included.
            await earlierWork?.value
            await self?.run(request, identifier: identifier, vault: vault)
        }
    }

    private func run(_ request: Request, identifier: UUID, vault: RecordingTranscriptVault) async {
        let stage: Stage
        do {
            stage = try await write(request, identifier: identifier, vault: vault)
        } catch is CancellationError {
            return // The person stopped it: its card is gone already.
        } catch let failure as RecordingTranscriptProblem {
            stage = .failed(failure.failure)
        } catch {
            var reason: String?
            reason.report(error)
            guard let reason else { return } // Cancelled, however the system says it.
            stage = .failed(.other(reason))
        }
        guard show(stage, forRun: identifier), !waiting.isEmpty else { return }
        switch stage {
        case .saved, .failed:
            if let recording = current?.request.recording { announce(RecordingTranscriptWording.summary(of: stage, recording: recording)) }
            beginNextWaiting()
        case .preparing, .needsModel, .downloading, .transcribing: break
        }
    }

    /// Shows a run's stage while its card is there.
    @discardableResult
    private func show(_ stage: Stage, forRun identifier: UUID) -> Bool {
        guard identifier == runIdentifier, current != nil else { return false }
        current?.stage = stage
        return true
    }

    private func write(_ request: Request, identifier: UUID, vault: RecordingTranscriptVault) async throws -> Stage {
        let language = try await language(for: request)
        switch await transcriber.readiness(of: language) {
        case .ready: break
        case .unsupported: throw RecordingTranscriptProblem(.languageNotSupported(language))
        case .needsDownload, .downloading:
            guard request.downloadsModel else { return .needsModel(language: language) }
            show(.downloading(part: 0), forRun: identifier)
            try await transcriber.downloadModel(for: language) { [weak self] part in
                Task { @MainActor in self?.report(part, forRun: identifier) }
            }
        }
        try Task.checkCancellation()
        guard let location = try await vault.recordingLocation(recording(ofRun: identifier, otherwise: request)) else {
            throw RecordingTranscriptProblem(.recordingMissing)
        }
        try Task.checkCancellation()
        show(.transcribing(part: 0), forRun: identifier)
        let phrases = try await phrases(in: location, language: language, forRun: identifier)
        try Task.checkCancellation()
        let paragraphs = await Self.paragraphs(of: phrases)
        try Task.checkCancellation()
        guard !paragraphs.isEmpty else { throw RecordingTranscriptProblem(.noSpeech) }
        return .saved(try await vault.save(recording(ofRun: identifier, otherwise: request), language, paragraphs))
    }

    /// Off the main actor: hours of speech are tens of thousands of words.
    @concurrent
    nonisolated private static func paragraphs(of phrases: [TimedSpeechPhrase]) async -> [TranscriptParagraph] {
        TranscriptParagraphRules().paragraphs(of: phrases)
    }

    private func phrases(in location: URL, language: String, forRun identifier: UUID) async throws -> [TimedSpeechPhrase] {
        do {
            return try await transcriber.phrases(in: location, language: language) { [weak self] part in
                Task { @MainActor in self?.report(part, forRun: identifier) }
            }
        } catch let error as RecordingTranscribingError {
            switch error {
            case .languageNotSupported: throw RecordingTranscriptProblem(.languageNotSupported(language))
            case .modelNotInstalled: throw RecordingTranscriptProblem(.modelNotInstalled(language))
            case .noAudio: throw RecordingTranscriptProblem(.noAudio)
            case .recordingUnreadable: throw RecordingTranscriptProblem(.recordingUnreadable)
            }
        }
    }

    /// The request's language, else the one Settings names, else the device's own, among those the device can transcribe.
    private func language(for request: Request) async throws -> String {
        let languages = await transcriber.languages()
        try Task.checkCancellation()
        guard !languages.isEmpty else { throw RecordingTranscriptProblem(.transcriptionUnavailable) }
        let wanted = request.language ?? preferences.wantedLanguage
        guard let language = SpokenLanguageChoice.closest(to: wanted, among: languages) else {
            throw RecordingTranscriptProblem(.languageNotSupported(wanted))
        }
        return language
    }

    /// Where the run's recording is now: it may have been renamed since the run began.
    private func recording(ofRun identifier: UUID, otherwise request: Request) -> VaultPath {
        identifier == runIdentifier ? current?.request.recording ?? request.recording : request.recording
    }

    /// Reports come from other threads and may overtake each other: the part never goes back.
    private func report(_ part: Double, forRun identifier: UUID) {
        guard identifier == runIdentifier, let current else { return }
        switch current.stage {
        case .downloading(let shownPart) where part > shownPart: self.current?.stage = .downloading(part: min(part, 1))
        case .transcribing(let shownPart) where part > shownPart: self.current?.stage = .transcribing(part: min(part, 1))
        case .preparing, .needsModel, .downloading, .transcribing, .saved, .failed: break
        }
    }
}

/// A failure on its way to the card.
struct RecordingTranscriptProblem: Error {
    let failure: RecordingTranscriptFailure

    init(_ failure: RecordingTranscriptFailure) { self.failure = failure }
}
