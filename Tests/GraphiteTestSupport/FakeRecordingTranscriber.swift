/**
 * File: FakeRecordingTranscriber.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Speech recognition that answers with made-up words, so no test reads sound, runs a speech model or downloads one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

/// A transcriber a test sets up. It never opens the recording it is given.
public actor FakeRecordingTranscriber: RecordingTranscribing {
    private var knownLanguages = ["en_US", "fr_FR"]
    private var readinessByLanguage: [String: SpokenLanguageReadiness] = [:]
    private var recognizedPhrases = [TimedSpeechPhrase(parts: [TimedSpeechPart(text: "Hello.", startSeconds: 0, endSeconds: 1)])]
    private var failure: RecordingTranscribingError?
    /// While true a call waits, reporting what the test tells it to, until it is let go or cancelled.
    private var holdsCalls = false
    private var heldCalls: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var reportToHeldCall: (@Sendable (Double) -> Void)?

    public private(set) var downloadedLanguages: [String] = []
    /// The names of the recordings it was given, in order, with the language.
    public private(set) var transcribed: [(recording: String, language: String)] = []
    public private(set) var cancelledCallCount = 0
    private var runningCount = 0
    /// The most recordings it was given at a time.
    public private(set) var largestRunningCount = 0

    public init() {}

    public func setLanguages(_ languages: [String]) { knownLanguages = languages }
    public func setReadiness(_ readiness: SpokenLanguageReadiness, of language: String) { readinessByLanguage[language] = readiness }
    public func setPhrases(_ phrases: [TimedSpeechPhrase]) { recognizedPhrases = phrases }
    public func setFailure(_ error: RecordingTranscribingError?) { failure = error }
    public func holdCalls() { holdsCalls = true }

    public var isHoldingACall: Bool { !heldCalls.isEmpty }
    public func report(_ part: Double) { reportToHeldCall?(part) }

    public func letCallsGo() {
        holdsCalls = false
        for continuation in heldCalls.values { continuation.resume() }
        heldCalls = [:]
    }

    // MARK: RecordingTranscribing

    public func languages() -> [String] { knownLanguages }

    public func readiness(of language: String) -> SpokenLanguageReadiness {
        knownLanguages.contains(language) ? readinessByLanguage[language] ?? .ready : .unsupported
    }

    public func downloadModel(for language: String, reportProgress: @escaping @Sendable (Double) -> Void) async throws {
        downloadedLanguages.append(language)
        try await waitIfHeld(reportProgress)
        readinessByLanguage[language] = .ready
    }

    public func phrases(in recording: URL, language: String, reportProgress: @escaping @Sendable (Double) -> Void) async throws -> [TimedSpeechPhrase] {
        transcribed.append((recording.lastPathComponent, language))
        runningCount += 1
        largestRunningCount = max(largestRunningCount, runningCount)
        defer { runningCount -= 1 }
        try await waitIfHeld(reportProgress)
        if let failure { throw failure }
        return recognizedPhrases
    }

    private func waitIfHeld(_ reportProgress: @escaping @Sendable (Double) -> Void) async throws {
        guard holdsCalls else { return }
        let identifier = UUID()
        reportToHeldCall = reportProgress
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled { continuation.resume() } else { heldCalls[identifier] = continuation }
            }
        } onCancel: {
            Task { await self.release(identifier) }
        }
        if Task.isCancelled {
            cancelledCallCount += 1
            throw CancellationError()
        }
    }

    private func release(_ identifier: UUID) {
        heldCalls.removeValue(forKey: identifier)?.resume()
    }
}
