/**
 * File: GuideVideosHostedTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Plays the scenes of the Graphite Guide's short videos (Guide/Videos) in Graphite's window while the
 *              simulator's screen is recorded from outside, and rehearses steps given one at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if os(iOS)
import XCTest
import GraphiteCore
@testable import GraphiteUI

/// Docs/Guide-videos-todo.md, section 2. Runs only with `TEST_RUNNER_GRAPHITE_GUIDE_VIDEOS` given to xcodebuild as the path
/// of a file, where it writes when each scene begins and ends; `scripts/record-guide-videos.sh` reads it and records the
/// simulator's screen during each scene, which waits for it. `GRAPHITE_GUIDE_VIDEO_SCENES` names the topics, separated by
/// commas. A finger goes through the app's own queue of screen events (`GuideVideoTouches`). Nothing plays sound.
@MainActor
final class GuideVideosHostedTests: XCTestCase {
    static let marksVariable = "GRAPHITE_GUIDE_VIDEOS"
    static let scenesVariable = "GRAPHITE_GUIDE_VIDEO_SCENES"
    static let rehearsalVariable = "GRAPHITE_GUIDE_VIDEO_REHEARSAL"

    override func setUp() async throws {
        // SwiftUI builds the elements a scene finds its buttons by only while an assistive technology asks for them.
        if ProcessInfo.processInfo.environment[Self.marksVariable] != nil || ProcessInfo.processInfo.environment[Self.rehearsalVariable] != nil {
            try SettingsHostedTestCase.setAccessibilityRuntimeEnabled(true)
        }
    }

    override func tearDown() async throws { try SettingsHostedTestCase.setAccessibilityRuntimeEnabled(false) }

    func testPlayTheScenesOfTheGuidesVideosForTheirRecordings() async throws {
        let environment = ProcessInfo.processInfo.environment
        // Returns rather than skipping: the suites' skip count may not rise (FR-93), and this is not a missing capability.
        guard let marksPath = environment[Self.marksVariable] else { return }
        XCTAssertNil(GuideVideoTouches.unavailableReason)
        let marks = GuideVideoLog(path: marksPath)
        let topics = (environment[Self.scenesVariable] ?? "").split(separator: ",").map(String.init)
        XCTAssertFalse(topics.isEmpty, "\(Self.scenesVariable) names the scenes to play.")
        for topic in topics {
            guard let performance = try Self.performance(of: topic) else { continue }
            let stage = try await GuideVideoStage.open(performance, for: self)
            try await mark(topic, "begin", in: marks)
            let times = GuideVideoTimes()
            var phase = "end"
            do {
                try await expectThroughout(seconds: 0.8)
                try await stage.play(performance.steps, times: times)
            } catch {
                phase = "stopped"
                XCTFail("\(topic) stopped: \(error)")
            }
            try times.write(to: "\(marks.path).times-\(topic).json", screen: stage.screenSize)
            try await mark(topic, phase, in: marks)
            stage.close()
        }
    }

    /// Plays steps written into a file one line at a time, and answers each in a file beside it, so a scene is worked out
    /// without a run for every try. The first line is a performance, each other line a step, and `quit` ends it.
    func testRehearseStepsWrittenIntoAFile() async throws {
        guard let path = ProcessInfo.processInfo.environment[Self.rehearsalVariable] else { return }
        let answers = GuideVideoLog(path: path + ".answers")
        var stage: GuideVideoStage?
        var playedLineCount = 0
        try await waitUntil("the rehearsal ends", timeoutSeconds: 1_500, pollingIntervalSeconds: 0.1) {
            let lines = (try? String(contentsOfFile: path, encoding: .utf8))?.components(separatedBy: "\n").dropLast() ?? [] // Not written yet: no lines.
            guard lines.count > playedLineCount else { return false }
            let line = lines[playedLineCount]
            playedLineCount += 1
            if line == "quit" { return true }
            do {
                let data = Data(line.utf8)
                if let performance = try? JSONDecoder().decode(GuideVideoScene.Performance.self, from: data) { // Any other line is a step.
                    stage?.close()
                    stage = try await GuideVideoStage.open(performance, for: self)
                } else {
                    let found = try await stage?.perform(try JSONDecoder().decode(GuideVideoStep.self, from: data)) ?? []
                    try answers.append(found.map { line in line + "\n" }.joined())
                }
                try answers.append("done \(playedLineCount)\n")
            } catch {
                try answers.append("failed \(playedLineCount): \(error)\n")
            }
            return false
        }
        stage?.close()
    }

    // MARK: Helpers

    /// The scene's steps for this device; nil when it has none.
    private static func performance(of topic: String) throws -> GuideVideoScene.Performance? {
        let file = FixtureFolders.repositoryRoot.appendingPathComponent("Guide/Videos/\(topic).json")
        guard FileManager.default.fileExists(atPath: file.path) else { throw GuideVideoError.sceneNotFound(topic) }
        let scene = try JSONDecoder().decode(GuideVideoScene.self, from: Data(contentsOf: file))
        return GuideVideoStage.isPhone ? scene.iphone : scene.ipad
    }

    /// Tells the recording script that a scene begins or ends, and waits until it has started or stopped recording it (the
    /// file `<marks>.<phase>-<topic>`), so each scene is recorded on its own, from its first frame.
    private func mark(_ topic: String, _ phase: String, in marks: GuideVideoLog) async throws {
        // The last picture stays a moment, and recordVideo writes a picture only when the next one comes.
        if phase == "end" { try await expectThroughout(seconds: 1.4) }
        try marks.append("\(topic) \(phase)\n")
        try await waitUntil("the recording of \(topic) has \(phase == "begin" ? "started" : "stopped")", timeoutSeconds: 60) {
            FileManager.default.fileExists(atPath: marks.path + ".\(phase)-\(topic)")
        }
    }
}

/// A text file the test adds lines to for the script outside.
@MainActor
private struct GuideVideoLog {
    let path: String

    init(path: String) {
        self.path = path
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
    }

    func append(_ text: String) throws {
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
        defer { try? handle.close() } // The text is written; a file that will not close loses nothing.
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }
}
#endif
