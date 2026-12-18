/**
 * File: ResponsivenessLines.swift
 * -------------------------------
 * Layer: Apple
 * Description: The lines the responsiveness recorder writes (start, minute, hang, mark, conditions,
 *              stop), as typed values encoded to JSON.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import Foundation

// The lines the responsiveness recorder writes, one JSON object each (`ResponsivenessLog`).
// `scripts/responsiveness-report.py` reads them: keep the two in step. Every line has `type`
// and `date` (coordinated universal time, `DiagnosticRecords.timestamp`).

/// Recording began: the app's version and build, the system, the device, the thresholds, and
/// the image of Graphite's own code with its UUID, for its dSYM.
struct ResponsivenessStartLine: Encodable {
    struct Thresholds: Encodable {
        let countedMilliseconds: Int
        let hangMilliseconds: Int
        let sampleIntervalMilliseconds: Int
    }

    let type = "start"
    let date: String
    let version: String
    let build: String
    let system: String
    let device: String
    let thresholds: Thresholds
    let conditions: ProcessConditions
    let images: [[String: String]]

    init(date: Date, conditions: ProcessConditions) {
        let information = Bundle.main.infoDictionary ?? [:]
        self.date = DiagnosticRecords.timestamp(date)
        version = information["CFBundleShortVersionString"] as? String ?? "?"
        build = information["CFBundleVersion"] as? String ?? "?"
        system = ProcessInfo.processInfo.operatingSystemVersionString
        device = ProcessConditions.deviceModel()
        thresholds = Thresholds(countedMilliseconds: Int(RunLoopPassRange.shortestCountedSeconds * 1_000),
                                hangMilliseconds: Int(ResponsivenessRecorder.hangSeconds * 1_000),
                                sampleIntervalMilliseconds: Int(ResponsivenessRecorder.watchIntervalSeconds * 1_000))
        self.conditions = conditions
        // This code's own image: the app's executable, into which the packages are linked.
        images = ThreadFrameNames.imagesDescription(of: [UInt(bitPattern: #dsohandle)])
    }
}

/// The passes of 50 ms or more of one minute (`ResponsivenessMinute`).
struct ResponsivenessMinuteLine: Encodable {
    let type = "minute"
    let date: String
    /// By range name (`RunLoopPassRange.recordName`).
    let counts: [String: Int]
    let modes: [String: Int]
    /// By the kind of file shown (`DiagnosticContext.shownFileKey`).
    let documents: [String: Int]
    let countedMilliseconds: Int
    let longestMilliseconds: Int
}

/// What Graphite showed and did (`DiagnosticContext`).
struct ResponsivenessContext: Encodable, Equatable {
    let values: [String: String]
    let recentEvents: [String]

    static func current() -> ResponsivenessContext {
        let contents = DiagnosticContext.contents()
        return ResponsivenessContext(values: contents.values, recentEvents: contents.recentEvents)
    }
}

/// One pass of 250 ms or more, from `date` for `milliseconds`, with where the main thread was.
struct ResponsivenessHangLine: Encodable {
    struct Stack: Encodable {
        let count: Int
        /// Return addresses, newest frame first, in hexadecimal.
        let frames: [String]
    }

    let type = "hang"
    let date: String
    let milliseconds: Int
    /// Written while the pass still went on, after it ran 3 seconds; the line written when it
    /// ends (`isOngoing` false, the same `date`) gives its length.
    let isOngoing: Bool
    let mode: String?
    /// How late the watch came, when half a second or more: the process may not have run; from a
    /// second on it did not, and that time is left out of `milliseconds`.
    let watchLateSeconds: Double?
    let conditions: ProcessConditions
    let context: ResponsivenessContext
    let sampleIntervalMilliseconds: Int?
    let sampleCount: Int?
    /// How many samples found the main thread running, waiting, ... (`ThreadActivity.RunState`).
    let runStates: [String: Int]?
    let mainThreadProcessorMilliseconds: Int?
    let stacksLeftOut: String?
    let stacks: [Stack]?
    /// Every thread, once, when the main thread waited.
    let otherThreads: [ThreadSnapshot]?
    /// `image + offset (nearest exported symbol)` of every address above.
    let frameNames: [String: String]?
    /// The images of every address above, with load address and UUID for `atos`.
    let images: [[String: String]]?
}

/// The person marked a slow moment; the passes of the 30 seconds before.
struct ResponsivenessMarkLine: Encodable {
    struct RecentPass: Encodable {
        let secondsBefore: Double
        let milliseconds: Int
        let mode: String
    }

    let type = "mark"
    let date: String
    let note: String
    let recentPasses: [RecentPass]
    let context: ResponsivenessContext
    let conditions: ProcessConditions
}

/// Every five minutes, the device's state.
struct ResponsivenessConditionsLine: Encodable {
    let type = "conditions"
    let date: String
    let conditions: ProcessConditions
}

/// Recording was turned off.
struct ResponsivenessStopLine: Encodable {
    let type = "stop"
    let date: String
}

enum ResponsivenessLines {
    static func hang(startDate: Date, milliseconds: Double, mode: String?, isOngoing: Bool, watchLateSeconds: Double?,
                     samples: SampleFields?, conditions: ProcessConditions) -> ResponsivenessHangLine {
        ResponsivenessHangLine(
            date: DiagnosticRecords.timestamp(startDate), milliseconds: Int(milliseconds.rounded()), isOngoing: isOngoing, mode: mode,
            watchLateSeconds: watchLateSeconds.map { seconds in (seconds * 100).rounded() / 100 },
            conditions: conditions, context: .current(),
            sampleIntervalMilliseconds: samples.map { _ in Int(ResponsivenessRecorder.watchIntervalSeconds * 1_000) },
            sampleCount: samples?.sampleCount, runStates: samples?.runStates,
            mainThreadProcessorMilliseconds: samples?.mainThreadProcessorMilliseconds, stacksLeftOut: samples?.stacksLeftOut,
            stacks: samples?.stacks, otherThreads: samples?.otherThreads, frameNames: samples?.frameNames, images: samples?.images)
    }

    /// What a hang line says of its samples.
    struct SampleFields {
        let sampleCount: Int
        let runStates: [String: Int]
        let mainThreadProcessorMilliseconds: Int?
        var stacksLeftOut: String?
        var stacks: [ResponsivenessHangLine.Stack]?
        var otherThreads: [ThreadSnapshot]?
        var frameNames: [String: String]?
        var images: [[String: String]]?
    }

    static func sampleFields(_ samples: HangSamples, mainThreadProcessorMicroseconds: UInt64?,
                             keptStackCount: Int, includesStacks: Bool) -> SampleFields {
        var fields = SampleFields(sampleCount: samples.sampleCount, runStates: samples.countsByRunState,
                                  mainThreadProcessorMilliseconds: mainThreadProcessorMicroseconds.map { microseconds in Int(microseconds / 1_000) })
        guard includesStacks else {
            fields.stacksLeftOut = "The day's file reached its size limit."
            return fields
        }
        let stacks = samples.heaviestStacks(limit: keptStackCount)
        fields.stacks = stacks.map { entry in
            ResponsivenessHangLine.Stack(count: entry.count, frames: entry.stack.map(ThreadFrameNames.hexadecimal))
        }
        fields.otherThreads = samples.otherThreads
        let addresses = Set(stacks.flatMap { entry in entry.stack } + (samples.otherThreads ?? []).flatMap { snapshot in snapshot.frames }).sorted()
        fields.frameNames = Dictionary(uniqueKeysWithValues: addresses.map { address in
            (ThreadFrameNames.hexadecimal(address), ThreadFrameNames.describe(address))
        })
        fields.images = ThreadFrameNames.imagesDescription(of: addresses)
        return fields
    }

    static func mark(note: String, date: Date, uptime: Double, recentPasses: [RunLoopPass],
                     context: ResponsivenessContext, conditions: ProcessConditions) -> ResponsivenessMarkLine {
        ResponsivenessMarkLine(
            date: DiagnosticRecords.timestamp(date), note: note,
            recentPasses: recentPasses.map { pass in
                ResponsivenessMarkLine.RecentPass(secondsBefore: ((uptime - pass.endUptime) * 10).rounded() / 10,
                                                  milliseconds: Int((pass.seconds * 1_000).rounded()), mode: pass.mode)
            },
            context: context, conditions: conditions)
    }
}
