/**
 * File: GuideVideosMacHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Plays the scenes of the Graphite Guide's short videos (Guide/Videos) in the Mac app's own window and writes
 *              the window's pictures while they play, and rehearses steps given one at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
@testable import GraphiteUI

/// Docs/Guide-videos-todo.md, section 2: the Mac's clips, recorded from inside the app so that nothing reads the screen.
/// Runs only with `TEST_RUNNER_GRAPHITE_GUIDE_VIDEOS_MAC` given to xcodebuild as a folder; `scripts/record-guide-videos-mac.sh`
/// builds a test copy with a bundle identifier of its own and keeps its windows out of sight. Each scene writes its pictures,
/// how long each stays (`frames.txt`) and the times of its steps (`times.json`) into `<folder>/<topic>`. Nothing plays sound.
@MainActor
final class GuideVideosMacHostedTests: XCTestCase {
    static let folderVariable = "GRAPHITE_GUIDE_VIDEOS_MAC"
    static let sceneVariable = "GRAPHITE_GUIDE_VIDEO_SCENE"
    static let rehearsalVariable = "GRAPHITE_GUIDE_VIDEO_MAC_REHEARSAL"

    /// One scene a launch: the app's own window then has only the guide in its list of vaults, as a reader's.
    func testPlayASceneOfTheGuidesVideosAndWriteItsPictures() async throws {
        let environment = ProcessInfo.processInfo.environment
        // Returns rather than skipping: the suites' skip count may not rise (FR-93), and this is not a missing capability.
        guard let folder = environment[Self.folderVariable], let topic = environment[Self.sceneVariable] else { return }
        let output = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(topic, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        // An error thrown out of an async test aborted the app (MacPDFArrangeMenusInAppHostedTests), so it is reported here.
        do {
            let file = FixtureFolders.repositoryRoot.appendingPathComponent("Guide/Videos/\(topic).json")
            let scene = try JSONDecoder().decode(GuideVideoScene.self, from: Data(contentsOf: file))
            guard let performance = scene.mac else { return XCTFail("\(topic) has no steps for the Mac.") }
            let stage = try await GuideVideoMacStage.open(performance, for: self)
            let times = GuideVideoTimes()
            let recorder = GuideVideoMacRecorder(picture: stage.picture, folder: output, times: times)
            recorder.start()
            try await expectThroughout(seconds: 0.8)
            try await stage.play(performance.steps, times: times)
            try await expectThroughout(seconds: 1.4)
            let summary = try recorder.stop()
            print("GRAPHITE-GUIDE-VIDEO \(topic): \(summary)")
            try times.write(to: output.appendingPathComponent("times.json").path, screen: stage.stageSize)
        } catch {
            XCTFail("\(topic) stopped: \(error)")
        }
    }

    /// As the iPad's rehearsal (`GuideVideosHostedTests`): a performance on the first line of the file, a step on each other
    /// line, `quit` at the end, and an answer to each in a file beside it.
    func testRehearseStepsWrittenIntoAFile() async throws {
        guard let path = ProcessInfo.processInfo.environment[Self.rehearsalVariable] else { return }
        let answers = GuideVideoLog(path: path + ".answers")
        var stage: GuideVideoMacStage?
        var playedLineCount = 0
        try await waitUntil("the rehearsal ends", timeoutSeconds: 1_200, pollingIntervalSeconds: 0.1) {
            let lines = (try? String(contentsOfFile: path, encoding: .utf8))?.components(separatedBy: "\n").dropLast() ?? [] // Not written yet: no lines.
            guard lines.count > playedLineCount else { return false }
            let line = lines[playedLineCount]
            playedLineCount += 1
            if line == "quit" { return true }
            do {
                let data = Data(line.utf8)
                if let performance = try? JSONDecoder().decode(GuideVideoScene.Performance.self, from: data) { // Any other line is a step.
                    stage = try await GuideVideoMacStage.open(performance, for: self)
                } else {
                    let found = try await stage?.perform(try JSONDecoder().decode(GuideVideoStep.self, from: data)) ?? []
                    try answers.append(found.map { found in found + "\n" }.joined())
                }
                try answers.append("done \(playedLineCount)\n")
            } catch {
                try answers.append("failed \(playedLineCount): \(error)\n")
            }
            return false
        }
    }
}
#endif
