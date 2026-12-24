/**
 * File: RecordingShortcutsTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The recording shortcuts find the window that has its vault open, wait for one at a launch, and say why they cannot.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteUI
import GraphiteCore
import GraphiteTestSupport

@MainActor
final class RecordingShortcutsTests: XCTestCase {
    private let openWindows = OpenWindows()
    private let clock = ManualClock()
    private var started: [String] = []
    private var recordingWindowName: String?
    /// Holds the windows' starts until it is ended, as the microphone's question does.
    private var startGate: AsyncStream<Void>?
    /// The registry holds its windows weakly.
    private var keptWindows: [OpenWindow] = []

    private var shortcuts: RecordingShortcuts { RecordingShortcuts(openWindows: openWindows, clock: clock) }

    @discardableResult
    private func addWindow(named name: String) -> OpenWindow {
        let window = OpenWindow(name: { name }, isRecording: { [weak self] in self?.recordingWindowName == name },
                                saveOpenDocuments: {}, keepUnsavedDocuments: { _ in true }, presentProblem: { _ in }, hasVaultOpen: { _ in false },
                                openVaultIdentifier: { nil }, hasFileInTab: { _ in false }, follow: { _ in }, corePluginDidSwitch: { _, _ in })
        window.recordingCommands = RecordingWindowCommands(start: { [weak self] request in
            self?.started.append(name + ": " + (request.name ?? "no name"))
            if let startGate = self?.startGate { for await _ in startGate {} }
        }, stop: { [weak self] in
            self?.recordingWindowName = nil
            return name + ".m4a"
        })
        keptWindows.append(window)
        openWindows.add(window)
        return window
    }

    private func failure(of action: () async throws -> Void) async -> RecordingShortcutFailure? {
        do { try await action() } catch { return error as? RecordingShortcutFailure }
        return nil
    }

    func testTheWindowInFrontRecords() async throws {
        let first = addWindow(named: "First"), second = addWindow(named: "Second")
        openWindows.windowHasSettled(first)
        openWindows.windowHasSettled(second)
        openWindows.windowCameToFront(first)
        try await shortcuts.start(name: "Interview", note: nil, file: nil)
        openWindows.windowCameToFront(second)
        try await shortcuts.start(name: nil, note: nil, file: nil)
        XCTAssertEqual(started, ["First: Interview", "Second: no name"])
    }

    func testALaunchIsWaitedFor() async throws {
        let shortcuts = shortcuts
        let start = Task { try await shortcuts.start(name: "Interview", note: nil, file: nil) }
        try await waitUntil("the shortcut waits for a window") { self.clock.pendingSleepCount == 1 }
        let window = addWindow(named: "First")
        XCTAssertEqual(started, [], "Its vault is not open yet.")
        openWindows.windowHasSettled(window)
        try await start.value
        XCTAssertEqual(started, ["First: Interview"])
        try await waitUntil("the wait's timer ends") { self.clock.pendingSleepCount == 0 }
    }

    func testAWindowThatNeverOpensIsSaid() async throws {
        let shortcuts = shortcuts
        let start = Task { await self.failure { try await shortcuts.start(name: nil, note: nil, file: nil) } }
        try await waitUntil("the shortcut waits for a window") { self.clock.pendingSleepCount == 1 }
        clock.advance(by: RecordingShortcuts.longestWindowOpening)
        let failure = await start.value
        XCTAssertEqual(failure, .noWindow)
    }

    /// Two windows are restored at a launch, and the other one opens its vault first.
    func testTheWindowInFrontIsWaitedForWhileAnotherHasSettled() async throws {
        let front = addWindow(named: "Front"), other = addWindow(named: "Other")
        openWindows.windowCameToFront(front)
        openWindows.windowHasSettled(other)
        let shortcuts = shortcuts
        let start = Task { try await shortcuts.start(name: nil, note: nil, file: nil) }
        try await waitUntil("the shortcut waits for the window in front") { self.clock.pendingSleepCount == 1 }
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(started, [])
        openWindows.windowHasSettled(front)
        try await start.value
        XCTAssertEqual(started, ["Front: no name"])
    }

    func testAWindowInFrontThatDoesNotOpenItsVaultGivesWayToAnother() async throws {
        let front = addWindow(named: "Front"), other = addWindow(named: "Other")
        openWindows.windowCameToFront(front)
        openWindows.windowHasSettled(other)
        let shortcuts = shortcuts
        let start = Task { try await shortcuts.start(name: nil, note: nil, file: nil) }
        try await waitUntil("the shortcut waits for the window in front") { self.clock.pendingSleepCount == 1 }
        clock.advance(by: RecordingShortcuts.longestWindowOpening)
        try await start.value
        XCTAssertEqual(started, ["Other: no name"])
    }

    func testASecondStartWhileTheFirstIsUnderWayIsRefused() async throws {
        openWindows.windowHasSettled(addWindow(named: "First"))
        let (gate, opened) = AsyncStream.makeStream(of: Void.self)
        startGate = gate
        let shortcuts = shortcuts
        let firstStart = Task { try await shortcuts.start(name: "One", note: nil, file: nil) }
        try await waitUntil("the first start is under way") { self.started.count == 1 }
        var problem = await failure { try await shortcuts.start(name: "Two", note: nil, file: nil) }
        XCTAssertEqual(problem, .alreadyStarting)
        opened.finish()
        try await firstStart.value
        XCTAssertEqual(started, ["First: One"], "One note is made.")
        startGate = nil
        problem = await failure { try await shortcuts.start(name: "Three", note: nil, file: nil) }
        XCTAssertNil(problem, "Ended, it is in nobody's way.")
    }

    func testOneRecordingAtATimeAndStopFindsItsWindow() async throws {
        openWindows.windowHasSettled(addWindow(named: "First"))
        addWindow(named: "Second")
        var problem = await failure { _ = try await self.shortcuts.stop() }
        XCTAssertEqual(problem, .notRecording)
        recordingWindowName = "Second"
        problem = await failure { try await self.shortcuts.start(name: nil, note: nil, file: nil) }
        XCTAssertEqual(problem, .alreadyRecording(windowName: "Second"))
        XCTAssertEqual(started, [])
        let saved = try await shortcuts.stop()
        XCTAssertEqual(saved, "Second.m4a")
    }

    func testEveryFailureHasWords() {
        let failures: [RecordingShortcutFailure] = [.noWindow, .noVault, .audioRecorderTurnedOff, .alreadyRecording(windowName: "First"), .alreadyStarting, .startCancelled,
                                                    .earlierRecordingNotSaved,
                                                    .microphoneUnavailable(reason: "Microphone access is required."), .notStarted(reason: nil), .notRecording, .notSaved]
        XCTAssertEqual(Set(failures.map(\.message)).count, failures.count)
        XCTAssertFalse(failures.contains { failure in failure.message.isEmpty })
    }
}
