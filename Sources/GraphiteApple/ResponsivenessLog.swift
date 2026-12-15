/**
 * File: ResponsivenessLog.swift
 * -----------------------------
 * Layer: Apple
 * Description: The responsiveness recorder's files: one JSON object per line, one file per day, kept
 *              14 days and 64 MB at most, and the state of the device each line is written with.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */

import Foundation
import os

/// The responsiveness recorder's files, in `Library/Diagnostics/Responsiveness`: JSON Lines,
/// one file a day named `Responsiveness-2026-12-15.jsonl` (the day in coordinated universal
/// time), so a day's freezes read in order and a line cut short by a crash spoils only itself.
/// Old days go first: at most `keptDayCount` files and `maximumTotalBytes` in all. A day past
/// `maximumDailyBytes` still gets its lines, without their stacks (`isDayFull`).
///
/// Not thread-safe: the recorder uses it from its own queue only.
public final class ResponsivenessLog {
    static let folderName = "Responsiveness"
    static let keptDayCount = 14
    static let maximumTotalBytes = 64 * 1_024 * 1_024
    static let maximumDailyBytes = 16 * 1_024 * 1_024

    let folder: URL
    private var bytesWrittenToday: (fileName: String, byteCount: Int)?
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()
    private let log = Logger(subsystem: "com.graphite.study", category: "Responsiveness")

    init(folder: URL) {
        self.folder = folder
    }

    /// `Library/Diagnostics/Responsiveness` of the app's container.
    public static var defaultFolder: URL? {
        DiagnosticRecords.folder?.appendingPathComponent(folderName, isDirectory: true)
    }

    static func fileName(for date: Date) -> String {
        "Responsiveness-" + String(DiagnosticRecords.timestamp(date).prefix(10)) + ".jsonl"
    }

    /// Whether the day's file has reached `maximumDailyBytes`.
    func isDayFull(_ date: Date) -> Bool {
        byteCount(ofFileNamed: Self.fileName(for: date)) >= Self.maximumDailyBytes
    }

    /// Appends one line to the file of the day of `date`.
    func append(_ line: some Encodable, date: Date) {
        let fileName = Self.fileName(for: date)
        let location = folder.appendingPathComponent(fileName)
        do {
            var encoded = try encoder.encode(line)
            encoded.append(0x0A)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: location.path) {
                try Data().write(to: location)
                removeOldFiles()
            }
            let handle = try FileHandle(forWritingTo: location)
            defer { try? handle.close() } // the line is written; a failed close loses nothing
            try handle.seekToEnd()
            try handle.write(contentsOf: encoded)
            bytesWrittenToday = (fileName, byteCount(ofFileNamed: fileName) + encoded.count)
        } catch {
            log.error("A responsiveness line could not be written: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Removes the oldest days past `keptDayCount` files or `maximumTotalBytes`.
    func removeOldFiles() {
        let keys: [URLResourceKey] = [.fileSizeKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return } // no folder yet
        // The names sort by day.
        let newestFirst = entries.filter { entry in entry.pathExtension == "jsonl" }
            .sorted { leftFile, rightFile in leftFile.lastPathComponent > rightFile.lastPathComponent }
        var totalBytes = 0
        for (position, file) in newestFirst.enumerated() {
            totalBytes += (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 // unreadable: counted as empty
            // The newest file stays whatever its size: it is the one being written.
            guard position > 0, position >= Self.keptDayCount || totalBytes > Self.maximumTotalBytes else { continue }
            try? FileManager.default.removeItem(at: file) // best effort: tried again with the next day's file
        }
    }

    private func byteCount(ofFileNamed fileName: String) -> Int {
        if let bytesWrittenToday, bytesWrittenToday.fileName == fileName { return bytesWrittenToday.byteCount }
        let location = folder.appendingPathComponent(fileName)
        let size = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? Int) ?? 0 // no file yet: empty
        bytesWrittenToday = (fileName, size)
        return size
    }
}

/// The state of the device and the process that bears on how fast Graphite answers, written
/// with each freeze: memory in use, heat, Low Power Mode and how loaded the processors are.
struct ProcessConditions: Encodable, Equatable {
    let thermalState: String
    let lowPowerMode: Bool
    let activeProcessorCount: Int
    /// What the system counts against the app's memory limit (the footprint Xcode shows).
    let memoryFootprintMegabytes: Int?
    let loadAverageOneMinute: Double?

    static func current() -> ProcessConditions {
        var loadAverages = [Double](repeating: 0, count: 3)
        let hasLoadAverage = getloadavg(&loadAverages, 3) == 3
        return ProcessConditions(
            thermalState: thermalStateName(ProcessInfo.processInfo.thermalState),
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            activeProcessorCount: ProcessInfo.processInfo.activeProcessorCount,
            memoryFootprintMegabytes: memoryFootprintBytes().map { bytes in Int(bytes / 1_048_576) },
            loadAverageOneMinute: hasLoadAverage ? (loadAverages[0] * 100).rounded() / 100 : nil)
    }

    static func memoryFootprintBytes() -> UInt64? {
        var information = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &information) { informationPointer in
            informationPointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rawInformation in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rawInformation, &count)
            }
        }
        return result == KERN_SUCCESS ? information.phys_footprint : nil
    }

    static func thermalStateName(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }

    /// `iPad13,4` on an iPad, `Mac14,2` on a Mac.
    static func deviceModel() -> String {
        #if os(macOS)
        let name = "hw.model"
        #else
        let name = "hw.machine"
        #endif
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "?" }
        var characters = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &characters, &size, nil, 0) == 0 else { return "?" }
        return String(decoding: characters.prefix { character in character != 0 }.map { character in UInt8(bitPattern: character) }, as: UTF8.self)
    }
}
