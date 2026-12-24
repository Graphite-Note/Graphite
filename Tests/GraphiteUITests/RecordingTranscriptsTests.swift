/**
 * File: RecordingTranscriptsTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A transcript's run: its progress, cancel, the offered speech model, the ones that wait, and what goes wrong.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteUI
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport

/// Nothing here reads a recording: the transcriber answers with made-up words, and the vault is a list of saved transcripts.
@MainActor
final class RecordingTranscriptsTests: XCTestCase {
    private struct SavedTranscript: Equatable {
        let recording: VaultPath
        let language: String
        let paragraphs: [TranscriptParagraph]
    }

    private let transcriber = FakeRecordingTranscriber()
    private var saved: [SavedTranscript] = []
    private var announced: [String] = []
    private var missingRecordings: Set<VaultPath> = []

    private func makeTranscripts(deviceLanguage: String = "en_US") throws -> RecordingTranscripts {
        let deviceState = try IsolatedDeviceState(prefix: "RecordingTranscripts")
        addTeardownBlock { deviceState.remove() }
        let vault = RecordingTranscriptVault(recordingLocation: { [weak self] recording in
            self?.missingRecordings.contains(recording) == false ? URL(fileURLWithPath: "/nowhere/" + recording.rawValue) : nil
        }, save: { [weak self] recording, language, paragraphs in
            self?.saved.append(SavedTranscript(recording: recording, language: language, paragraphs: paragraphs))
            return try recording.parent.appending(recording.stem + " Transcript.md")
        })
        return RecordingTranscripts(transcriber: transcriber, preferences: RecordingTranscriptPreferences(defaults: deviceState.preferences, deviceLanguage: deviceLanguage),
                                    vault: { vault }, announce: { [weak self] sentence in self?.announced.append(sentence) })
    }

    private func path(_ rawPath: String) throws -> VaultPath { try VaultPath(rawPath) }

    private func waitForEnd(of transcripts: RecordingTranscripts) async throws {
        try await waitUntil("the transcript ends") { !transcripts.isWorking }
    }

    func testARecordingIsTranscribedInTheDevicesLanguageAndSaved() async throws {
        let transcripts = try makeTranscripts(deviceLanguage: "fr-CH")
        transcripts.transcribe(.init(recording: try path("Audio/Dana.m4a")))
        XCTAssertEqual(transcripts.current?.stage, .preparing)
        try await waitForEnd(of: transcripts)
        XCTAssertEqual(transcripts.current?.stage, .saved(try path("Audio/Dana Transcript.md")))
        XCTAssertEqual(saved, [SavedTranscript(recording: try path("Audio/Dana.m4a"), language: "fr_FR",
                                               paragraphs: [TranscriptParagraph(startSeconds: 0, text: "Hello.")])])
        transcripts.dismissSaved()
        XCTAssertNil(transcripts.current)
    }

    func testTheProgressGoesForwardOnly() async throws {
        let transcripts = try makeTranscripts()
        await transcriber.holdCalls()
        transcripts.transcribe(.init(recording: try path("Dana.m4a")))
        try await waitUntil("the recording is read") { await self.transcriber.isHoldingACall }
        XCTAssertEqual(transcripts.current?.stage, .transcribing(part: 0))
        await transcriber.report(0.5)
        try await waitUntil("half is shown") { transcripts.current?.stage == .transcribing(part: 0.5) }
        await transcriber.report(0.3)
        await transcriber.report(0.6)
        try await waitUntil("more is shown") { transcripts.current?.stage == .transcribing(part: 0.6) }
        await transcriber.letCallsGo()
        try await waitForEnd(of: transcripts)
        XCTAssertEqual(saved.count, 1)
    }

    func testCancelLeavesNothingAndTheRecordingCanBeTranscribedAgain() async throws {
        let transcripts = try makeTranscripts()
        await transcriber.holdCalls()
        transcripts.transcribe(.init(recording: try path("Dana.m4a")))
        try await waitUntil("the recording is read") { await self.transcriber.isHoldingACall }
        transcripts.cancelOrDismiss()
        XCTAssertNil(transcripts.current, "The card goes at once.")
        try await waitUntil("the recognition stops") { await self.transcriber.cancelledCallCount == 1 }
        XCTAssertEqual(saved, [])

        await transcriber.letCallsGo()
        transcripts.transcribe(.init(recording: try path("Dana.m4a")))
        try await waitForEnd(of: transcripts)
        XCTAssertEqual(saved.count, 1)
    }

    func testAMissingModelIsOfferedAndDownloadedOnlyWhenAsked() async throws {
        let transcripts = try makeTranscripts()
        await transcriber.setReadiness(.needsDownload, of: "en_US")
        transcripts.transcribe(.init(recording: try path("Dana.m4a")))
        try await waitForEnd(of: transcripts)
        XCTAssertEqual(transcripts.current?.stage, .needsModel(language: "en_US"))
        var downloads = await transcriber.downloadedLanguages
        XCTAssertEqual(downloads, [], "Nothing is downloaded unasked.")

        transcripts.cancelOrDismiss()
        XCTAssertNil(transcripts.current)
        downloads = await transcriber.downloadedLanguages
        XCTAssertEqual(downloads, [], "Not Now downloads nothing.")

        transcripts.transcribe(.init(recording: try path("Dana.m4a")))
        try await waitForEnd(of: transcripts)
        transcripts.downloadModelAndTranscribe()
        try await waitForEnd(of: transcripts)
        downloads = await transcriber.downloadedLanguages
        XCTAssertEqual(downloads, ["en_US"])
        XCTAssertEqual(saved.count, 1)
    }

    func testTheDownloadShowsItsProgressAndCanBeCancelled() async throws {
        let transcripts = try makeTranscripts()
        await transcriber.setReadiness(.needsDownload, of: "en_US")
        await transcriber.holdCalls()
        transcripts.transcribe(.init(recording: try path("Dana.m4a"), language: "en_US", downloadsModel: true))
        try await waitUntil("the download runs") { await self.transcriber.isHoldingACall }
        await transcriber.report(0.25)
        try await waitUntil("a quarter is shown") { transcripts.current?.stage == .downloading(part: 0.25) }
        transcripts.cancelOrDismiss()
        try await waitUntil("the download stops") { await self.transcriber.cancelledCallCount == 1 }
        XCTAssertNil(transcripts.current)
        let transcribed = await transcriber.transcribed
        XCTAssertTrue(transcribed.isEmpty)
    }

    func testOneRecordingAtATimeAndTheOthersWait() async throws {
        let transcripts = try makeTranscripts()
        await transcriber.holdCalls()
        transcripts.transcribe(.init(recording: try path("One.m4a")))
        transcripts.transcribe(.init(recording: try path("Two.m4a")))
        transcripts.transcribe(.init(recording: try path("One.m4a")))
        XCTAssertEqual(transcripts.waiting.map(\.recording.name), ["Two.m4a"], "One.m4a is being transcribed already.")
        try await waitUntil("the first is read") { await self.transcriber.isHoldingACall }
        await transcriber.letCallsGo()
        try await waitUntil("both are saved") { self.saved.count == 2 }
        try await waitForEnd(of: transcripts)
        let largestRunningCount = await transcriber.largestRunningCount
        XCTAssertEqual(largestRunningCount, 1)
        XCTAssertEqual(announced, ["The transcript of “One.m4a” was saved as “One Transcript.md”."])
        XCTAssertEqual(transcripts.current?.stage, .saved(try path("Two Transcript.md")))
    }

    func testARecordingAskedForWhileAModelIsOfferedWaitsForTheAnswer() async throws {
        let transcripts = try makeTranscripts()
        await transcriber.setReadiness(.needsDownload, of: "en_US")
        transcripts.transcribe(.init(recording: try path("One.m4a")))
        try await waitUntil("the model is offered") { transcripts.current?.stage == .needsModel(language: "en_US") }
        transcripts.transcribe(.init(recording: try path("Two.m4a")))
        XCTAssertEqual(transcripts.current?.request.recording.name, "One.m4a", "The offer stays.")
        XCTAssertEqual(transcripts.waiting.map(\.recording.name), ["Two.m4a"])
        transcripts.downloadModelAndTranscribe()
        try await waitUntil("both are saved") { self.saved.count == 2 }
        XCTAssertEqual(saved.map(\.recording.name), ["One.m4a", "Two.m4a"])
    }

    func testStopEndsTheRunAndForgetsTheOnesThatWait() async throws {
        let transcripts = try makeTranscripts()
        await transcriber.holdCalls()
        transcripts.transcribe(.init(recording: try path("One.m4a")))
        transcripts.transcribe(.init(recording: try path("Two.m4a")))
        try await waitUntil("the first is read") { await self.transcriber.isHoldingACall }
        transcripts.stop()
        try await waitUntil("the recognition stops") { await self.transcriber.cancelledCallCount == 1 }
        XCTAssertNil(transcripts.current)
        XCTAssertEqual(transcripts.waiting, [])
        XCTAssertEqual(saved, [])
    }

    func testWhatGoesWrongIsSaid() async throws {
        let transcripts = try makeTranscripts(deviceLanguage: "ar_EG")
        func failure(of request: RecordingTranscripts.Request) async throws -> RecordingTranscriptFailure? {
            transcripts.transcribe(request)
            try await waitForEnd(of: transcripts)
            guard case .failed(let failure)? = transcripts.current?.stage else { return nil }
            return failure
        }
        let recording = try path("Dana.m4a")
        var problem = try await failure(of: .init(recording: recording))
        XCTAssertEqual(problem, .languageNotSupported("ar_EG"), "Another language is never taken in its place.")
        for (error, expected): (RecordingTranscribingError, RecordingTranscriptFailure) in [
            (.noAudio, .noAudio), (.recordingUnreadable, .recordingUnreadable), (.modelNotInstalled, .modelNotInstalled("en_US")),
            (.languageNotSupported, .languageNotSupported("en_US"))
        ] {
            await transcriber.setFailure(error)
            problem = try await failure(of: .init(recording: recording, language: "en_US"))
            XCTAssertEqual(problem, expected)
        }
        await transcriber.setFailure(nil)
        await transcriber.setPhrases([])
        problem = try await failure(of: .init(recording: recording, language: "en_US"))
        XCTAssertEqual(problem, .noSpeech, "No empty note is written.")
        missingRecordings = [recording]
        problem = try await failure(of: .init(recording: recording, language: "en_US"))
        XCTAssertEqual(problem, .recordingMissing)
        await transcriber.setLanguages([])
        problem = try await failure(of: .init(recording: recording, language: "en_US"))
        XCTAssertEqual(problem, .transcriptionUnavailable)
        XCTAssertEqual(saved, [])
    }

    func testTryAgainRunsTheSameRequest() async throws {
        let transcripts = try makeTranscripts()
        await transcriber.setFailure(.recordingUnreadable)
        transcripts.transcribe(.init(recording: try path("Dana.m4a"), language: "fr_FR"))
        try await waitForEnd(of: transcripts)
        await transcriber.setFailure(nil)
        transcripts.tryAgain()
        try await waitForEnd(of: transcripts)
        XCTAssertEqual(saved.map(\.language), ["fr_FR"])
    }

    func testARecordingRenamedMeanwhileGetsItsTranscriptAtItsNewPlace() async throws {
        let transcripts = try makeTranscripts()
        await transcriber.holdCalls()
        transcripts.transcribe(.init(recording: try path("Audio/One.m4a")))
        transcripts.transcribe(.init(recording: try path("Audio/Two.m4a")))
        try await waitUntil("the first is read") { await self.transcriber.isHoldingACall }
        transcripts.followMove(from: try path("Audio"), to: try path("Interviews"))
        await transcriber.letCallsGo()
        try await waitUntil("both are saved") { self.saved.count == 2 }
        XCTAssertEqual(saved.map(\.recording.rawValue), ["Interviews/One.m4a", "Interviews/Two.m4a"])
    }

    func testEveryFailureHasWordsAndTheOfferSaysWhatIsDownloadedAndWhatStays() {
        let failures: [RecordingTranscriptFailure] = [.transcriptionUnavailable, .languageNotSupported("ar_EG"), .modelNotInstalled("en_US"), .noSpeech, .noAudio,
                                                      .recordingUnreadable, .recordingMissing, .recordingNotDownloaded, .other("Disk full.")]
        XCTAssertEqual(Set(failures.map(RecordingTranscriptWording.message(for:))).count, failures.count)
        XCTAssertEqual(RecordingTranscriptWording.languageName("fr_FR", in: Locale(identifier: "en_US")), "French (France)")
        let offer = RecordingTranscriptWording.modelOffer(language: "fr_FR")
        XCTAssertTrue(offer.contains("downloads it from Apple") && offer.contains("the recording stays on this device"), offer)
    }
}
