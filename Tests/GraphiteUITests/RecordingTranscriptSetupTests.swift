/**
 * File: RecordingTranscriptSetupTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: The Transcribe Recording sheet offers only languages the device knows, and says when a model is downloaded.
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

@MainActor
final class RecordingTranscriptSetupTests: XCTestCase {
    private let transcriber = FakeRecordingTranscriber()

    private func loadedSetup(wantedLanguage: String, existingFiles: Set<String> = []) async throws -> RecordingTranscriptSetup {
        let setup = RecordingTranscriptSetup(recording: try VaultPath("Audio/Dana.m4a"), transcriber: transcriber, wantedLanguage: wantedLanguage,
                                             fileExists: { path in existingFiles.contains(path.rawValue) })
        await setup.load()
        await setup.readReadiness()
        return setup
    }

    func testTheDevicesLanguageIsChosenAndReady() async throws {
        let setup = try await loadedSetup(wantedLanguage: "fr-CH")
        XCTAssertEqual(setup.languages.map(Set.init), ["en_US", "fr_FR"])
        XCTAssertEqual(setup.language, "fr_FR")
        XCTAssertEqual(setup.request, .init(recording: setup.recording, language: "fr_FR", downloadsModel: false))
        XCTAssertNil(setup.problem)
        XCTAssertNil(setup.earlierTranscript)
    }

    func testAMissingModelIsPartOfWhatTheButtonStarts() async throws {
        await transcriber.setReadiness(.needsDownload, of: "en_US")
        let setup = try await loadedSetup(wantedLanguage: "en_US")
        XCTAssertEqual(setup.request?.downloadsModel, true)
        let downloads = await transcriber.downloadedLanguages
        XCTAssertEqual(downloads, [], "Opening the sheet downloads nothing.")
        setup.language = "fr_FR"
        XCTAssertNil(setup.request, "Not before the other language's model is known to be there.")
        await setup.readReadiness()
        XCTAssertEqual(setup.request?.downloadsModel, false)
    }

    func testALanguageTheDeviceDoesNotKnowIsSaidAndLeavesTheChoice() async throws {
        let setup = try await loadedSetup(wantedLanguage: "ar_EG")
        XCTAssertNil(setup.language)
        XCTAssertNil(setup.request)
        XCTAssertNotNil(setup.problem)
        setup.language = "en_US"
        await setup.readReadiness()
        XCTAssertNil(setup.problem)
        XCTAssertNotNil(setup.request)
    }

    func testADeviceThatCannotTranscribeSaysSo() async throws {
        await transcriber.setLanguages([])
        let setup = try await loadedSetup(wantedLanguage: "en_US")
        XCTAssertEqual(setup.problem, RecordingTranscriptWording.message(for: .transcriptionUnavailable))
        XCTAssertNil(setup.request)
    }

    func testAnEarlierTranscriptIsFound() async throws {
        let setup = try await loadedSetup(wantedLanguage: "en_US", existingFiles: ["Audio/Dana Transcript.md"])
        XCTAssertEqual(setup.earlierTranscript?.rawValue, "Audio/Dana Transcript.md")
    }

    func testTheChoicesInSettingsAreKept() throws {
        let deviceState = try IsolatedDeviceState(prefix: "RecordingTranscriptPreferences")
        addTeardownBlock { deviceState.remove() }
        let preferences = RecordingTranscriptPreferences(defaults: deviceState.preferences, deviceLanguage: "de-CH")
        XCTAssertFalse(preferences.transcribesAfterStop, "No transcript follows a recording until that is chosen.")
        XCTAssertEqual(preferences.wantedLanguage, "de-CH")
        preferences.transcribesAfterStop = true
        preferences.language = "fr_FR"
        let read = RecordingTranscriptPreferences(defaults: deviceState.preferences, deviceLanguage: "de-CH")
        XCTAssertTrue(read.transcribesAfterStop)
        XCTAssertEqual(read.wantedLanguage, "fr_FR")
        read.language = nil
        XCTAssertNil(RecordingTranscriptPreferences(defaults: deviceState.preferences, deviceLanguage: "de-CH").language)
    }
}
