import XCTest
import os
import GraphiteTestSupport
@testable import GraphiteApple

/// The freeze recorder on the test's own main run loop: a main thread held for 400 ms leaves a
/// `hang` line with where it waited, its minute is counted, and a mark lists the pass; a hang past
/// 3 s is written while it lasts; time the process did not run is left out; a pass in the
/// background is not a freeze, and the minute under way is written as the app may end.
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

    func testAHangStillGoingAfterThreeSecondsIsWrittenWhileItLastsAndAgainWhenItEnds() throws {
        let folder = try TemporaryVault.make(prefix: "ResponsivenessRecorder", for: self).root.appendingPathComponent("Responsiveness")
        // A test clock four times as fast as real time: the hang passes 3 s in about 0.75 s.
        let recorder = ResponsivenessRecorder(clock: .fasterThanRealTime(by: 4), startsUnderDebugger: true)
        recorder.start(folder: folder)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        // The main thread waits until the ongoing line is on disk, at most 10 s.
        let release = DispatchSemaphore(value: 0)
        let ongoingLineWritten = OSAllocatedUnfairLock(initialState: false)
        DispatchQueue.main.async { release.wait() }
        Self.checkEvery10Milliseconds(until: Date().addingTimeInterval(10), { Self.fileText(in: folder).contains("\"isOngoing\":true") }) { found in
            ongoingLineWritten.withLock { written in written = found }
            // Another second on the test clock before the hang ends.
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.25) { release.signal() }
        }
        // Returns once the held block is done; the pass ends when the loop next goes to sleep.
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        recorder.stop()
        recorder.waitForPendingWork()

        XCTAssertTrue(ongoingLineWritten.withLock { written in written }, "Written while the main thread was still held.")
        let lines = try recordedLines(in: folder)
        let hangs = lines.filter { line in line["type"] as? String == "hang" && (line["milliseconds"] as? Int ?? 0) >= 3_000 }
        XCTAssertEqual(hangs.count, 2, "The ongoing line, then the line of the ended hang: \(lines)")
        let ongoing = try XCTUnwrap(hangs.first)
        let ended = try XCTUnwrap(hangs.last)
        XCTAssertEqual(ongoing["isOngoing"] as? Bool, true)
        XCTAssertNil(ongoing["mode"], "The mode is known when the pass ends.")
        XCTAssertGreaterThanOrEqual(ongoing["sampleCount"] as? Int ?? 0, 10)
        XCTAssertNotNil(ongoing["stacks"] as? [[String: Any]])
        XCTAssertNotNil(ongoing["otherThreads"] as? [[String: Any]], "Every thread, as the main thread waited.")
        XCTAssertEqual(ended["isOngoing"] as? Bool, false)
        XCTAssertNotNil(ended["mode"] as? String)
        XCTAssertGreaterThan(ended["milliseconds"] as? Int ?? 0, (ongoing["milliseconds"] as? Int ?? 0) + 500, "The ended line has the whole length.")
        let timestamps = ISO8601DateFormatter()
        timestamps.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let ongoingStart = try XCTUnwrap(timestamps.date(from: ongoing["date"] as? String ?? ""))
        let endedStart = try XCTUnwrap(timestamps.date(from: ended["date"] as? String ?? ""))
        XCTAssertEqual(ongoingStart.timeIntervalSince(endedStart), 0, accuracy: 0.3, "Both lines give the hang's start.")
    }

    func testTimeTheProcessDidNotRunIsNotTakenForAFreeze() throws {
        let folder = try TemporaryVault.make(prefix: "ResponsivenessRecorder", for: self).root.appendingPathComponent("Responsiveness")
        // The test moves this clock 30 s ahead at once, as the uptime moves for a process suspended 30 s.
        let suspendedSeconds = OSAllocatedUnfairLock(initialState: 0.0)
        let clock = ResponsivenessClock(monotonicSeconds: { ProcessInfo.processInfo.systemUptime + suspendedSeconds.withLock { seconds in seconds } },
                                        date: { Date().addingTimeInterval(suspendedSeconds.withLock { seconds in seconds }) })
        let recorder = ResponsivenessRecorder(clock: clock, startsUnderDebugger: true)
        recorder.start(folder: folder)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        // Suspended in the middle of a 400 ms pass: the watch sees it before the pass ends.
        holdMainThread(runningSeconds: 0.2, suspendedSeconds: suspendedSeconds, thenRunningSeconds: 0.2)
        // Suspended at the end of a 400 ms pass: the pass may end before the watch runs again.
        holdMainThread(runningSeconds: 0.4, suspendedSeconds: suspendedSeconds, thenRunningSeconds: 0)
        recorder.stop()
        recorder.waitForPendingWork()

        let lines = try recordedLines(in: folder)
        let hangs = lines.filter { line in line["type"] as? String == "hang" }
        XCTAssertFalse(hangs.contains { hang in hang["isOngoing"] as? Bool == true }, "No ongoing line for 30 s not run: \(hangs)")
        XCTAssertFalse(hangs.contains { hang in (hang["milliseconds"] as? Int ?? 0) >= 10_000 }, "\(hangs)")
        XCTAssertEqual(hangs.filter { hang in (350...2_000).contains(hang["milliseconds"] as? Int ?? 0) }.count, 2,
                       "Each pass written with the time it ran: \(hangs)")
        XCTAssertTrue(hangs.allSatisfy { hang in (hang["watchLateSeconds"] as? Double ?? 0) >= 29 }, "\(hangs)")
        let minutes = lines.filter { line in line["type"] as? String == "minute" }
        XCTAssertFalse(minutes.contains { minute in (minute["longestMilliseconds"] as? Int ?? 0) >= 10_000 }, "\(minutes)")
    }

    /// Holds the main thread on a semaphore, moving the test clock 30 s ahead after `runningSeconds`.
    private func holdMainThread(runningSeconds: Double, suspendedSeconds: OSAllocatedUnfairLock<Double>, thenRunningSeconds: Double) {
        let release = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { release.wait() }
        DispatchQueue.global().asyncAfter(deadline: .now() + runningSeconds) {
            suspendedSeconds.withLock { seconds in seconds += 30 }
            guard thenRunningSeconds > 0 else {
                release.signal()
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + thenRunningSeconds) { release.signal() }
        }
        RunLoop.main.run(until: Date().addingTimeInterval(runningSeconds + thenRunningSeconds + 0.4))
    }

    func testAPassInTheBackgroundIsNotAFreezeAndTheMinuteIsWrittenAsTheAppMayEnd() throws {
        let folder = try TemporaryVault.make(prefix: "ResponsivenessRecorder", for: self).root.appendingPathComponent("Responsiveness")
        let notificationCenter = NotificationCenter()
        let wentToBackground = Notification.Name("TestWentToBackground")
        let cameToForeground = Notification.Name("TestCameToForeground")
        // As on the iPad and the iPhone, where going to the background is also when the app may end.
        let recorder = ResponsivenessRecorder(
            startsUnderDebugger: true, notificationCenter: notificationCenter,
            applicationStateNotifications: ApplicationStateNotifications(wentToBackground: wentToBackground, cameToForeground: cameToForeground,
                                                                         mayEnd: wentToBackground))
        recorder.start(folder: folder)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        holdMainThread(seconds: 0.15)
        recorder.waitForPendingWork()

        notificationCenter.post(name: wentToBackground, object: nil)
        let countedAsTheAppLeft = try countedPasses(in: folder)
        XCTAssertGreaterThanOrEqual(countedAsTheAppLeft["100-250ms"] ?? 0, 1, "The held pass's minute, written before it is over.")
        // Off screen: the app switcher's snapshot, the app's observers.
        holdMainThread(seconds: 0.4)
        recorder.waitForPendingWork()
        XCTAssertEqual(try countedPasses(in: folder), countedAsTheAppLeft)
        XCTAssertFalse(try recordedLines(in: folder).contains { line in line["type"] as? String == "hang" }, "Off screen is not a freeze.")

        notificationCenter.post(name: cameToForeground, object: nil)
        holdMainThread(seconds: 0.4)
        recorder.stop()
        recorder.waitForPendingWork()
        let hangs = try recordedLines(in: folder).filter { line in line["type"] as? String == "hang" }
        XCTAssertEqual(hangs.count, 1, "Back on screen, a held pass is a freeze again: \(hangs)")
        let counted = try countedPasses(in: folder)
        XCTAssertEqual(counted["100-250ms"], countedAsTheAppLeft["100-250ms"], "Nothing counted twice: \(counted)")
        XCTAssertGreaterThanOrEqual(counted["250-500ms"] ?? 0, 1, "\(counted)")
    }

    /// Holds the main thread on a semaphore for `seconds`, then lets its run loop go to sleep.
    private func holdMainThread(seconds: Double) {
        let release = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { release.wait() }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { release.signal() }
        RunLoop.main.run(until: Date().addingTimeInterval(seconds + 0.35))
    }

    /// Every `minute` line's counts, added up by range.
    private func countedPasses(in folder: URL) throws -> [String: Int] {
        try recordedLines(in: folder).filter { line in line["type"] as? String == "minute" }
            .reduce(into: [String: Int]()) { totals, minute in
                for (range, count) in minute["counts"] as? [String: Int] ?? [:] { totals[range, default: 0] += count }
            }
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

    /// Off the main thread, checks `condition` every 10 ms until it holds or `deadline`, then calls `done`.
    private static func checkEvery10Milliseconds(until deadline: Date, _ condition: @escaping @Sendable () -> Bool,
                                                 done: @escaping @Sendable (Bool) -> Void) {
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.01) {
            if condition() { return done(true) }
            guard Date() < deadline else { return done(false) }
            checkEvery10Milliseconds(until: deadline, condition, done: done)
        }
    }

    private static func fileText(in folder: URL) -> String {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { file in file.pathExtension == "jsonl" }
            .compactMap { file in try? String(contentsOf: file, encoding: .utf8) }.joined()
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

private extension ResponsivenessClock {
    /// Both clocks run `factor` times as fast as real time from the moment it is made.
    static func fasterThanRealTime(by factor: Double) -> ResponsivenessClock {
        let originUptime = ProcessInfo.processInfo.systemUptime
        let originDate = Date()
        return ResponsivenessClock(monotonicSeconds: { originUptime + (ProcessInfo.processInfo.systemUptime - originUptime) * factor },
                                   date: { originDate.addingTimeInterval(Date().timeIntervalSince(originDate) * factor) })
    }
}
