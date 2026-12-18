import XCTest
import GraphiteTestSupport
@testable import GraphiteApple

/// What the freeze recorder counts: the ranges of a main run loop pass, the time the process did
/// not run, a minute's counts, the stacks of a freeze grouped with their counts, and the files it keeps.
final class ResponsivenessMeasuresTests: XCTestCase {
    private func makeFolder() throws -> URL {
        try TemporaryVault.make(prefix: "ResponsivenessMeasures", for: self).root
    }

    private func pass(serial: UInt64 = 1, milliseconds: Double, mode: String = "kCFRunLoopDefaultMode", endDate: Date = Date()) -> RunLoopPass {
        RunLoopPass(serial: serial, startUptime: 100, endUptime: 100 + milliseconds / 1_000, mode: mode, endDate: endDate)
    }

    func testAPassUnder50MillisecondsIsNotCountedAndEachRangeStartsAtItsLowerEdge() {
        XCTAssertNil(RunLoopPassRange(seconds: 0.049))
        XCTAssertEqual(RunLoopPassRange(seconds: 0.05), .from50To100Milliseconds)
        XCTAssertEqual(RunLoopPassRange(seconds: 0.0999), .from50To100Milliseconds)
        XCTAssertEqual(RunLoopPassRange(seconds: 0.1), .from100To250Milliseconds)
        XCTAssertEqual(RunLoopPassRange(seconds: 0.25), .from250To500Milliseconds)
        XCTAssertEqual(RunLoopPassRange(seconds: 0.5), .from500To1000Milliseconds)
        XCTAssertEqual(RunLoopPassRange(seconds: 1), .overOneSecond)
        XCTAssertEqual(RunLoopPassRange(seconds: 3_600), .overOneSecond)
        XCTAssertEqual(RunLoopPassRange.allCases.map(\.recordName), ["50-100ms", "100-250ms", "250-500ms", "500-1000ms", "over1s"])
    }

    func testTimeTheProcessDidNotRunIsLeftOutOfAPassAndForgottenOnceOver() {
        var pauses = ProcessPauses()
        pauses.add(fromUptime: 10, toUptime: 40)
        pauses.add(fromUptime: 50, toUptime: 50)
        pauses.add(fromUptime: 60, toUptime: 61)
        XCTAssertEqual(pauses.pauses, [10...40, 60...61], "An empty pause is not kept.")
        XCTAssertEqual(pauses.seconds(fromUptime: 9.7, toUptime: 40.3), 30, accuracy: 1e-9, "A pass across the whole pause.")
        XCTAssertEqual(pauses.seconds(fromUptime: 39, toUptime: 60.5), 1.5, accuracy: 1e-9, "Only the parts inside the pass.")
        XCTAssertEqual(pauses.seconds(fromUptime: 41, toUptime: 59), 0, "A pass between pauses.")

        var pass = RunLoopPass(serial: 1, startUptime: 9.7, endUptime: 40.3, mode: "kCFRunLoopDefaultMode",
                               endDate: Date(timeIntervalSince1970: 1_000))
        pass.notRunningSeconds = pauses.seconds(fromUptime: pass.startUptime, toUptime: pass.endUptime)
        XCTAssertEqual(pass.seconds, 0.6, accuracy: 1e-9, "The pass ran 0.6 s.")
        XCTAssertEqual(pass.startDate.timeIntervalSince1970, 1_000 - 30.6, accuracy: 1e-6, "It began 30.6 s before its end.")
        XCTAssertEqual(RunLoopPassRange(seconds: pass.seconds), .from500To1000Milliseconds)

        pauses.forget(endingBefore: 40)
        XCTAssertEqual(pauses.pauses, [60...61])
        for start in 0..<(ProcessPauses.maximumKept + 5) { pauses.add(fromUptime: Double(100 + start), toUptime: Double(100 + start) + 0.5) }
        XCTAssertEqual(pauses.pauses.count, ProcessPauses.maximumKept, "The oldest go first.")
        XCTAssertEqual(pauses.pauses.last, Double(100 + ProcessPauses.maximumKept + 4)...Double(100 + ProcessPauses.maximumKept + 4) + 0.5)
    }

    func testAMinuteCountsItsPassesByRangeModeAndFileAndWritesOneLine() throws {
        let date = Date(timeIntervalSince1970: 1_797_340_000)
        var minute = ResponsivenessMinute(minuteNumber: ResponsivenessMinute.minuteNumber(of: date))
        XCTAssertTrue(minute.isEmpty)
        minute.add(pass(milliseconds: 30, endDate: date), document: "a .pdf file")
        XCTAssertTrue(minute.isEmpty, "A pass under 50 ms is left out.")
        minute.add(pass(milliseconds: 60, endDate: date), document: "a .pdf file")
        minute.add(pass(milliseconds: 70, mode: "UITrackingRunLoopMode", endDate: date), document: "a .pdf file")
        minute.add(pass(milliseconds: 1_200, endDate: date), document: nil)
        let line = minute.line()
        XCTAssertEqual(line.type, "minute")
        XCTAssertEqual(line.date, "2026-12-15T13:06:00.000Z", "The minute's start.")
        XCTAssertEqual(line.counts, ["50-100ms": 2, "over1s": 1])
        XCTAssertEqual(line.modes, ["kCFRunLoopDefaultMode": 2, "UITrackingRunLoopMode": 1])
        XCTAssertEqual(line.documents, ["a .pdf file": 2, "unknown": 1])
        XCTAssertEqual(line.countedMilliseconds, 1_330)
        XCTAssertEqual(line.longestMilliseconds, 1_200)
    }

    func testTheSameStackIsCountedOnceAndTheMostSeenComesFirst() {
        var samples = HangSamples(serial: 7, startUptime: 0, startProcessorMicroseconds: nil)
        let rendering: [UInt] = [0x10, 0x20, 0x30]
        let waiting: [UInt] = [0x40, 0x30]
        samples.add(stack: waiting, runState: "waiting")
        samples.add(stack: rendering, runState: "running")
        samples.add(stack: rendering, runState: "running")
        samples.add(stack: [], runState: "unknown")
        XCTAssertEqual(samples.sampleCount, 4)
        XCTAssertEqual(samples.countsByRunState, ["running": 2, "waiting": 1, "unknown": 1])
        let heaviest = samples.heaviestStacks(limit: 5)
        XCTAssertEqual(heaviest.map(\.stack), [rendering, waiting], "An empty stack is not kept.")
        XCTAssertEqual(heaviest.map(\.count), [2, 1])
        XCTAssertEqual(samples.heaviestStacks(limit: 1).map(\.stack), [rendering])
    }

    func testTheLogWritesOneJSONObjectPerLineInTheDaysFile() throws {
        let folder = try makeFolder()
        let log = ResponsivenessLog(folder: folder)
        let date = Date(timeIntervalSince1970: 1_797_340_000)
        XCTAssertEqual(ResponsivenessLog.fileName(for: date), "Responsiveness-2026-12-15.jsonl")
        log.append(ResponsivenessStopLine(date: "first/one"), date: date)
        log.append(ResponsivenessConditionsLine(date: "second", conditions: .current()), date: date)
        let text = try String(contentsOf: folder.appendingPathComponent("Responsiveness-2026-12-15.jsonl"), encoding: .utf8)
        let lines = text.split(separator: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(text.hasSuffix("\n"))
        XCTAssertEqual(lines.first, #"{"date":"first/one","type":"stop"}"#, "Keys sorted, slashes left as they are.")
        XCTAssertTrue(lines.last?.hasPrefix(#"{"conditions":{"#) ?? false, text)
        XCTAssertFalse(log.isDayFull(date))
    }

    func testADayIsFullAtItsSizeLimit() throws {
        let folder = try makeFolder()
        let date = Date(timeIntervalSince1970: 1_797_340_000)
        let location = folder.appendingPathComponent(ResponsivenessLog.fileName(for: date))
        XCTAssertTrue(FileManager.default.createFile(atPath: location.path, contents: nil))
        let handle = try FileHandle(forWritingTo: location)
        try handle.truncate(atOffset: UInt64(ResponsivenessLog.maximumDailyBytes))
        try handle.close()
        XCTAssertTrue(ResponsivenessLog(folder: folder).isDayFull(date))
        XCTAssertFalse(ResponsivenessLog(folder: folder).isDayFull(date.addingTimeInterval(86_400)), "The next day starts empty.")
    }

    func testOldDaysGoFirstPastFourteenFilesOrSixtyFourMegabytes() throws {
        let folder = try makeFolder()
        let dayNames = (1...16).map { day in String(format: "Responsiveness-2026-11-%02d.jsonl", day) }
        for name in dayNames { XCTAssertTrue(FileManager.default.createFile(atPath: folder.appendingPathComponent(name).path, contents: Data("{}\n".utf8))) }
        try Data().write(to: folder.appendingPathComponent("notes.txt"))
        ResponsivenessLog(folder: folder).removeOldFiles()
        var remaining = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(remaining, (["notes.txt"] + Array(dayNames.suffix(14))).sorted(), "The 14 newest days stay; other files are left alone.")

        // Three days of 30 MB: the oldest goes, as two already make 60 MB.
        for name in remaining where name.hasSuffix(".jsonl") { try FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
        let largeNames = ["Responsiveness-2026-12-01.jsonl", "Responsiveness-2026-12-02.jsonl", "Responsiveness-2026-12-03.jsonl"]
        for name in largeNames {
            let location = folder.appendingPathComponent(name)
            XCTAssertTrue(FileManager.default.createFile(atPath: location.path, contents: nil))
            let handle = try FileHandle(forWritingTo: location)
            try handle.truncate(atOffset: 30 * 1_024 * 1_024)
            try handle.close()
        }
        ResponsivenessLog(folder: folder).removeOldFiles()
        remaining = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { name in name.hasSuffix(".jsonl") }.sorted()
        XCTAssertEqual(remaining, Array(largeNames.suffix(2)))
    }

    /// The other diagnostic records keep their 80 newest files and leave the recorder's folder alone.
    func testTheDiagnosticRecordsKeepEightyFilesAndLeaveFoldersAlone() throws {
        let folder = try makeFolder()
        let subfolder = folder.appendingPathComponent(ResponsivenessLog.folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: subfolder.path)
        for number in 0..<85 {
            let location = folder.appendingPathComponent(String(format: "MainThreadStall-%03d.json", number))
            try Data("{}".utf8).write(to: location)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(1_000 + number))], ofItemAtPath: location.path)
        }
        DiagnosticRecords.removeOldestFiles(in: folder)
        let remaining = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertTrue(remaining.contains(ResponsivenessLog.folderName), "The oldest entry, a folder, stays.")
        XCTAssertEqual(remaining.filter { name in name.hasSuffix(".json") }.count, DiagnosticRecords.maximumFileCount)
        XCTAssertFalse(remaining.contains("MainThreadStall-004.json"), "The oldest records went.")
        XCTAssertTrue(remaining.contains("MainThreadStall-005.json"))
    }
}
