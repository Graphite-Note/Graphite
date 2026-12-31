/**
 * File: BaseWholeVaultBenchmark.swift
 * -----------------------------------
 * Layer: Benchmarks
 * Description: Times a base over every file of a made-up vault, in a table and in groups, with the processor
 *              instructions of each step, which a busy Mac does not change.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

/// `GraphiteBenchmarks everyfile`: loading the records and working out the rows, as `BaseDocumentModel.runQuery` does.
struct BaseWholeVaultBenchmark {
    static let argument = "everyfile"
    private static let fileCount = 32_000
    private static let sampleCount = 9
    private static let startDate = Date(timeIntervalSince1970: 1_790_000_000)
    private static let bases = [
        ("a table of every file", "views:\n  - type: table\n    name: Table\n    order: [file.name, status, rating]\n"),
        ("every file in groups", "views:\n  - type: table\n    name: Table\n    order: [file.name, author, file.mtime]\n    groupBy: {property: status, direction: ASC}\n"
            + "    sort: [{property: rating, direction: DESC}]\n")
    ]

    private struct UnexpectedResult: Error { let rowCount: Int }

    private struct Cost {
        var milliseconds: Double
        var millionInstructions: Double
    }

    static func run() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("GraphiteBaseWholeVaultBenchmark-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) } // A temporary folder the system clears anyway.
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        for batchStart in stride(from: 0, to: fileCount, by: 1_000) {
            try await index.update(try (batchStart..<batchStart + 1_000).map { number in try file(number) }, generation: "benchmark")
        }
        print("Made-up vault: \(fileCount) notes")
        for (name, baseText) in bases {
            let definition = try BaseDefinition.parse(baseText)
            var loads: [Cost] = [], runs: [Cost] = []
            for _ in 0..<sampleCount {
                let (load, run) = try await costs(of: definition, baseText: baseText, in: index)
                loads.append(load)
                runs.append(run)
            }
            printCosts("\(name), records loaded", loads)
            printCosts("\(name), rows worked out", runs)
        }
    }

    private static func file(_ number: Int) throws -> IndexedFile {
        let folder = "Notes \(number / 100 % 40)/Sub \(number / 100)"
        let text = "---\nstatus: \(["reading", "done", "planned"][number % 3])\nrating: \(number % 10)\nauthor: Person \(number % 200)\n"
            + "created: 2026-01-\(String(format: "%02d", number % 28 + 1))\n---\n#topic\(number % 30)\nA line with [[Note \(number + 1)]].\n"
        return IndexedFile(path: try VaultPath(String(format: "\(folder)/Note %05d.md", number)), size: text.utf8.count,
                           modified: startDate.addingTimeInterval(Double(number)), markdown: text)
    }

    private static func costs(of definition: BaseDefinition, baseText: String, in index: VaultIndex) async throws -> (load: Cost, run: Cost) {
        let contents = BaseRecordContents(baseSourceText: baseText, viewTypes: definition.views.map(\.type))
        let provider = index.baseRecordProvider(contents: contents)
        let environment = BaseEvaluationEnvironment(now: startDate, calendar: BaseDateFormatting.displayCalendar, declaredTypes: [:])
        let prefilter = BaseRecordPrefilter.extract(from: [], definition: definition, environment: environment, thisRecord: nil, provider: provider)
        let engine = BaseQueryEngine(definition: definition, environment: environment, thisRecord: nil, provider: provider)
        let (batch, load) = try await measured {
            try await index.baseRecords(matching: prefilter, contents: contents, reusing: LoadedBaseRecords(),
                                        conditions: BaseFilterConditions(filters: [], engine: engine)).batch
        }
        let (result, run) = await measured { engine.runNamingFilesLeftOut(viewIndex: 0, records: batch.records).result }
        guard result.displayedCount == fileCount else { throw UnexpectedResult(rowCount: result.displayedCount) }
        return (load, run)
    }

    private static func measured<Value>(_ work: () async throws -> Value) async rethrows -> (Value, Cost) {
        let clock = ContinuousClock()
        let instructions = instructionsSoFar(), start = clock.now
        let value = try await work()
        let duration = GraphiteBenchmarks.milliseconds(start.duration(to: clock.now))
        return (value, Cost(milliseconds: duration, millionInstructions: Double(instructionsSoFar() - instructions) / 1_000_000))
    }

    private static func instructionsSoFar() -> UInt64 {
        var usage = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in proc_pid_rusage(getpid(), RUSAGE_INFO_V4, rebound) }
        }
        return status == 0 ? usage.ri_instructions : 0
    }

    private static func printCosts(_ name: String, _ costs: [Cost]) {
        let times = costs.map(\.milliseconds).sorted(), instructions = costs.map(\.millionInstructions).sorted()
        print(String(format: "%@: %.1f ms (median of %d; fastest %.1f, slowest %.1f), %.0f million instructions", name,
                     GraphiteBenchmarks.percentile(50, ofAscending: times), costs.count, times.first ?? 0, times.last ?? 0,
                     GraphiteBenchmarks.percentile(50, ofAscending: instructions)))
    }
}
