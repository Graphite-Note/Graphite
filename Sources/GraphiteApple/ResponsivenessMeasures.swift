/**
 * File: ResponsivenessMeasures.swift
 * ----------------------------------
 * Layer: Apple
 * Description: What the responsiveness recorder measures: passes of the main run loop, the ranges it
 *              counts them in each minute, and the main thread's stacks sampled during a freeze.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import Foundation

/// One pass of the main run loop: from the moment it woke (or a nested run loop gave the
/// thread back) until it went to sleep again. Nothing the person does is answered in between.
struct RunLoopPass: Equatable, Sendable {
    /// Numbers the passes, so a pass's samples are told from the next pass's.
    let serial: UInt64
    /// On the uptime clock, in seconds.
    let startUptime: Double
    let endUptime: Double
    /// The run loop's mode as the pass ended: `kCFRunLoopDefaultMode`, `UITrackingRunLoopMode`
    /// while a finger scrolls or drags on the iPad, `NSEventTrackingRunLoopMode` while the Mac
    /// tracks the mouse, a menu or a resize.
    let mode: String
    /// The wall-clock time the pass ended.
    let endDate: Date
    /// The part of the pass the process did not run (`ProcessPauses`), left out of `seconds`.
    var notRunningSeconds: Double = 0

    /// How long the pass ran: from its start to its end, less the time the process did not run.
    var seconds: Double { max(0, endUptime - startUptime - notRunningSeconds) }
    var startDate: Date { endDate.addingTimeInterval(-(endUptime - startUptime)) }
}

/// The times the process did not run (suspended in the background, stopped, napping), seen as
/// the recorder's watch coming a second or more late, so that a pass across one is not taken for
/// a freeze. Uptimes in seconds.
struct ProcessPauses: Equatable {
    static let maximumKept = 64

    private(set) var pauses: [ClosedRange<Double>] = []

    mutating func add(fromUptime startUptime: Double, toUptime endUptime: Double) {
        guard endUptime > startUptime else { return }
        pauses.append(startUptime...endUptime)
        if pauses.count > Self.maximumKept { pauses.removeFirst(pauses.count - Self.maximumKept) }
    }

    /// How much of the time from `startUptime` to `endUptime` the process did not run.
    func seconds(fromUptime startUptime: Double, toUptime endUptime: Double) -> Double {
        pauses.reduce(0) { total, pause in
            total + max(0, min(pause.upperBound, endUptime) - max(pause.lowerBound, startUptime))
        }
    }

    /// Forgets the pauses over by `uptime`: no pass that starts later can contain them.
    mutating func forget(endingBefore uptime: Double) {
        pauses.removeAll { pause in pause.upperBound <= uptime }
    }
}

/// The ranges in which the recorder counts passes. A pass under 50 ms is not counted: at 60
/// frames a second it misses at most three frames.
enum RunLoopPassRange: Int, CaseIterable, Comparable, Sendable {
    case from50To100Milliseconds
    case from100To250Milliseconds
    case from250To500Milliseconds
    case from500To1000Milliseconds
    case overOneSecond

    static let shortestCountedSeconds = 0.05

    init?(seconds: Double) {
        switch seconds {
        case ..<Self.shortestCountedSeconds: return nil
        case ..<0.1: self = .from50To100Milliseconds
        case ..<0.25: self = .from100To250Milliseconds
        case ..<0.5: self = .from250To500Milliseconds
        case ..<1: self = .from500To1000Milliseconds
        default: self = .overOneSecond
        }
    }

    /// The name in the records, which the report reads.
    var recordName: String {
        switch self {
        case .from50To100Milliseconds: "50-100ms"
        case .from100To250Milliseconds: "100-250ms"
        case .from250To500Milliseconds: "250-500ms"
        case .from500To1000Milliseconds: "500-1000ms"
        case .overOneSecond: "over1s"
        }
    }

    static func < (leftRange: RunLoopPassRange, rightRange: RunLoopPassRange) -> Bool {
        leftRange.rawValue < rightRange.rawValue
    }
}

/// The passes of 50 ms or more of one minute, counted by range, by mode and by what Graphite
/// showed, written as one `minute` line when the minute is over.
struct ResponsivenessMinute: Equatable {
    /// Minutes since 1970, in coordinated universal time.
    let minuteNumber: Int
    private(set) var countsByRange: [RunLoopPassRange: Int] = [:]
    private(set) var countsByMode: [String: Int] = [:]
    private(set) var countsByDocument: [String: Int] = [:]
    private(set) var countedMilliseconds: Double = 0
    private(set) var longestMilliseconds: Double = 0

    init(minuteNumber: Int) {
        self.minuteNumber = minuteNumber
    }

    static func minuteNumber(of date: Date) -> Int {
        Int((date.timeIntervalSince1970 / 60).rounded(.down))
    }

    var isEmpty: Bool { countsByRange.isEmpty }

    /// Counts a pass; a pass under 50 ms is left out.
    mutating func add(_ pass: RunLoopPass, document: String?) {
        guard let range = RunLoopPassRange(seconds: pass.seconds) else { return }
        countsByRange[range, default: 0] += 1
        countsByMode[pass.mode, default: 0] += 1
        countsByDocument[document ?? "unknown", default: 0] += 1
        let milliseconds = pass.seconds * 1_000
        countedMilliseconds += milliseconds
        longestMilliseconds = max(longestMilliseconds, milliseconds)
    }

    func line() -> ResponsivenessMinuteLine {
        let start = Date(timeIntervalSince1970: Double(minuteNumber) * 60)
        var counts: [String: Int] = [:]
        for (range, count) in countsByRange { counts[range.recordName] = count }
        return ResponsivenessMinuteLine(date: DiagnosticRecords.timestamp(start), counts: counts, modes: countsByMode,
                                        documents: countsByDocument, countedMilliseconds: Int(countedMilliseconds.rounded()),
                                        longestMilliseconds: Int(longestMilliseconds.rounded()))
    }
}

/// The main thread's stacks sampled during one long pass, the same stack counted once with
/// the number of times it was seen, and what the thread was doing at each sample.
struct HangSamples {
    let serial: UInt64
    let startUptime: Double
    /// The main thread's processor time when sampling began, to tell work from waiting.
    let startProcessorMicroseconds: UInt64?
    private(set) var countsByStack: [[UInt]: Int] = [:]
    /// The order stacks were first seen, so that equal counts keep a stable order.
    private(set) var stacksInOrderSeen: [[UInt]] = []
    private(set) var countsByRunState: [String: Int] = [:]
    private(set) var sampleCount = 0
    /// Every thread's stack, taken once while the main thread waited.
    var otherThreads: [ThreadSnapshot]?
    /// Whether the part written while the pass was still going on has been written.
    var hasWrittenOngoingLine = false
    /// The longest the watch came late during the pass, in seconds: the process did not run then
    /// (suspended, App Nap) or the watch's thread was starved.
    var latestWatchDelaySeconds: Double = 0

    init(serial: UInt64, startUptime: Double, startProcessorMicroseconds: UInt64?) {
        self.serial = serial
        self.startUptime = startUptime
        self.startProcessorMicroseconds = startProcessorMicroseconds
    }

    mutating func add(stack: [UInt], runState: String) {
        sampleCount += 1
        countsByRunState[runState, default: 0] += 1
        guard !stack.isEmpty else { return }
        if countsByStack[stack] == nil { stacksInOrderSeen.append(stack) }
        countsByStack[stack, default: 0] += 1
    }

    /// The stacks seen most often first, at most `limit`.
    func heaviestStacks(limit: Int) -> [(stack: [UInt], count: Int)] {
        let counted = stacksInOrderSeen.enumerated().map { order, stack in (order: order, stack: stack, count: countsByStack[stack] ?? 0) }
        let sorted = counted.sorted { leftStack, rightStack in
            leftStack.count != rightStack.count ? leftStack.count > rightStack.count : leftStack.order < rightStack.order
        }
        return sorted.prefix(limit).map { entry in (stack: entry.stack, count: entry.count) }
    }
}

/// One thread's state and stack, taken while the main thread waited, to see what it waited for.
struct ThreadSnapshot: Equatable, Encodable {
    let name: String
    let runState: String
    let processorMilliseconds: UInt64?
    let isMainThread: Bool
    let frames: [UInt]

    private enum CodingKeys: String, CodingKey {
        case name, runState, processorMilliseconds, isMainThread, frames
    }

    /// The frames in hexadecimal, as in the hang's stacks.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(runState, forKey: .runState)
        try container.encodeIfPresent(processorMilliseconds, forKey: .processorMilliseconds)
        try container.encode(isMainThread, forKey: .isMainThread)
        try container.encode(frames.map(ThreadFrameNames.hexadecimal), forKey: .frames)
    }
}
