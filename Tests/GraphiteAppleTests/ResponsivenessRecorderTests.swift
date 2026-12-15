import XCTest
import GraphiteTestSupport
@testable import GraphiteApple

/// The freeze recorder on the test's own main run loop: a main thread held for 400 ms leaves a
/// `hang` line with where it waited, its minute is counted, and a mark lists the pass.
final class ResponsivenessRecorderTests: XCTestCase {
    func testAHeldMainThreadLeavesAHangLineWithWhereItWaitedAndAMarkListsIt() throws {
        let folder = try TemporaryVault.make(prefix: "ResponsivenessRecorder", for: self).root.appendingPathComponent("Responsiveness")
        let recorder = ResponsivenessRecorder(startsUnderDebugger: true)
        recorder.start(folder: folder)
        XCTAssertTrue(recorder.isRecording)
        // The pass under way when the recorder started ends first.
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        // The main thread waits 400 ms for another thread, as it would for a lock.
        let release = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { release.wait() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { release.signal() }
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        recorder.mark(note: "Marked by the test")
        recorder.stop()
        recorder.waitForPendingWork()
        XCTAssertFalse(recorder.isRecording)

        let lines = try recordedLines(in: folder)
        XCTAssertEqual(lines.first?["type"] as? String, "start")
        XCTAssertEqual(lines.last?["type"] as? String, "stop")
        let hang = try XCTUnwrap(lines.first { line in
            line["type"] as? String == "hang" && (390...2_000).contains(line["milliseconds"] as? Int ?? 0)
        }, "A hang line for the held pass: \(lines)")
        XCTAssertEqual(hang["isOngoing"] as? Bool, false)
        XCTAssertGreaterThanOrEqual(hang["sampleCount"] as? Int ?? 0, 5, "Sampled every 20 ms from 50 ms on.")
        XCTAssertGreaterThan((hang["runStates"] as? [String: Int])?["waiting"] ?? 0, 0, "The main thread waited: \(hang)")
        let stacks = try XCTUnwrap(hang["stacks"] as? [[String: Any]])
        XCTAssertFalse(stacks.isEmpty)
        let frameNames = try XCTUnwrap(hang["frameNames"] as? [String: String])
        XCTAssertTrue(frameNames.values.contains { name in name.contains("libsystem_kernel.dylib") }, "Asleep in the kernel: \(frameNames)")
        XCTAssertTrue((hang["images"] as? [[String: String]])?.contains { image in image["uuid"] != nil && image["loadAddress"] != nil } ?? false)
        let otherThreads = try XCTUnwrap(hang["otherThreads"] as? [[String: Any]], "Every thread, as the main thread waited.")
        XCTAssertTrue(otherThreads.contains { thread in thread["isMainThread"] as? Bool == true })
        XCTAssertNotNil(hang["conditions"] as? [String: Any])

        let minute = try XCTUnwrap(lines.first { line in line["type"] as? String == "minute" })
        XCTAssertGreaterThanOrEqual((minute["counts"] as? [String: Int])?["250-500ms"] ?? 0, 1, "\(minute)")
        let mark = try XCTUnwrap(lines.first { line in line["type"] as? String == "mark" })
        XCTAssertEqual(mark["note"] as? String, "Marked by the test")
        let recentPasses = try XCTUnwrap(mark["recentPasses"] as? [[String: Any]])
        XCTAssertTrue(recentPasses.contains { pass in (pass["milliseconds"] as? Int ?? 0) >= 390 }, "\(recentPasses)")
    }

    func testAStoppedRecorderWritesNothing() throws {
        let folder = try TemporaryVault.make(prefix: "ResponsivenessRecorder", for: self).root.appendingPathComponent("Responsiveness")
        let recorder = ResponsivenessRecorder()
        recorder.mark(note: "Not recording")
        recorder.stop()
        recorder.waitForPendingWork()
        XCTAssertFalse(recorder.isRecording)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    private func recordedLines(in folder: URL) throws -> [[String: Any]] {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { file in file.pathExtension == "jsonl" }.sorted { leftFile, rightFile in leftFile.path < rightFile.path }
        return try files.flatMap { file in
            try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map { line in
                try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            }
        }
    }
}
