/**
 * File: RecordingShortcuts.swift
 * ------------------------------
 * Layer: UI
 * Description: What the Start Recording and Stop Recording shortcuts do: the window that answers, and the answers when it cannot.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

/// What Start Recording was given in Shortcuts. Everything is optional: said to Siri, the phrase alone records in a new note.
struct RecordingNoteRequest: Equatable, Sendable {
    /// The new note's name; nil for the name any new note gets.
    var name: String?
    /// An existing note to record in, by name or by path in the vault, in place of a new one.
    var note: String?
    /// A file to open beside the note, by name or by path in the vault.
    var file: String?
}

/// Why a recording was not started or stopped, in words Siri can say.
public enum RecordingShortcutFailure: Error, Equatable, Sendable {
    case noWindow
    case noVault
    case audioRecorderTurnedOff
    case alreadyRecording(windowName: String)
    /// Another Start is still making its note.
    case alreadyStarting
    /// Stop came while Graphite waited for the microphone: nothing was recorded.
    case startCancelled
    case earlierRecordingNotSaved
    /// The microphone is refused to Graphite, with what the recorder says about it.
    case microphoneUnavailable(reason: String)
    case notStarted(reason: String?)
    case notRecording
    case notSaved

    public var message: String {
        switch self {
        case .noWindow: "Graphite's window did not open. Open Graphite, then try again."
        case .noVault: "Open a vault in Graphite first, then try again."
        case .audioRecorderTurnedOff: "Turn on Audio Recorder in Graphite's Settings › Core Plugins to record."
        case .alreadyRecording(let windowName): "Graphite is already recording, in \(windowName)."
        case .alreadyStarting: "Graphite is already starting a recording."
        case .startCancelled: "Graphite had not started recording yet, so nothing was recorded."
        case .earlierRecordingNotSaved: "An earlier recording is not saved yet. Save or delete it in Graphite, then try again."
        case .microphoneUnavailable(let reason): reason
        case .notStarted(let reason): reason ?? "Graphite could not start recording."
        case .notRecording: "Graphite is not recording."
        case .notSaved: "The recording stopped, but it could not be saved into the vault. It is kept: open Graphite to save it."
        }
    }
}

/// The recording shortcuts, over the windows of the process. The app gives one to its App Intents, which hold no other logic.
@MainActor
public struct RecordingShortcuts {
    /// How long a launch may take to open its window and the vault in it. The system gives up on an intent after about 30 s.
    static let longestWindowOpening = Duration.seconds(20)

    private let openWindows: OpenWindows
    private let clock: any ApplicationClock

    public init(processServices: ProcessServices) {
        self.init(openWindows: processServices.openWindows, clock: LiveApplicationClock())
    }

    init(openWindows: OpenWindows, clock: any ApplicationClock) {
        self.openWindows = openWindows
        self.clock = clock
    }

    /// Makes or opens the note in the window in front and starts recording. Returns once the recording runs.
    public func start(name: String?, note: String?, file: String?) async throws {
        if let recordingWindow = openWindows.all.first(where: { window in window.isRecording() }) {
            throw RecordingShortcutFailure.alreadyRecording(windowName: recordingWindow.name())
        }
        guard !openWindows.isRecordingShortcutStarting else { throw RecordingShortcutFailure.alreadyStarting }
        openWindows.isRecordingShortcutStarting = true
        defer { openWindows.isRecordingShortcutStarting = false }
        guard let window = await openWindows.settledWindow(within: Self.longestWindowOpening, clock: clock), let commands = window.recordingCommands else {
            throw RecordingShortcutFailure.noWindow
        }
        try await commands.start(RecordingNoteRequest(name: name, note: note, file: file))
    }

    /// Stops the recording, in whichever window it runs, and returns the name of the file it was saved as.
    public func stop() async throws -> String {
        guard let window = openWindows.all.first(where: { window in window.isRecording() }), let commands = window.recordingCommands else {
            throw RecordingShortcutFailure.notRecording
        }
        return try await commands.stop()
    }
}

/// What a window does for the recording shortcuts.
struct RecordingWindowCommands {
    let start: @MainActor (RecordingNoteRequest) async throws -> Void
    let stop: @MainActor () async throws -> String
}
