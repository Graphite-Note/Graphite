/**
 * File: BasesOfOneNoteBenchmark.swift
 * -----------------------------------
 * Layer: Benchmarks
 * Description: Times a note with 14 embedded bases over a made-up vault of 32,000 files and 3,000 tags: the first load
 *              and the run after a save, with a scan writing and without, and what the bases hold in memory.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex
import Synchronization

/// `GraphiteBenchmarks bases`: each base runs as `BaseDocumentModel.runQuery` runs it (`this`, the pre-filter, the
/// records, the property names, the engine), all 14 at once, as the embeds of a note start them. The vault is indexed
/// without being written to disk, and a scan is stood in for by its writes: batches of 64 notes, one after another.
struct BasesOfOneNoteBenchmark {
    static let argument = "bases"
    private static let fileCount = 32_000
    /// Every fifth file is a picture; the others are notes.
    private static let pictureInterval = 5
    private static let tagCount = 3_000
    private static let sampleCount = 7
    private static let cityCount = 40
    private static let personCount = 400
    private static let maximumPropertyKeys = 300
    private static let embeddingNote = "Dashboards/Going out.md"

    /// What one base keeps between runs, as its model does.
    private struct HeldBase: Sendable {
        let result: BaseQueryResult
        let loadedRecords: LoadedBaseRecords
    }

    /// A base of the made-up vault that finds no note, or runs with problems, measures nothing.
    private struct UnexpectedResult: Error {
        let viewName: String
        let problems: String
    }

    private struct Memory {
        let allocatedBytes: Int
        let footprintBytes: Int

        static func now() -> Memory {
            var statistics = malloc_statistics_t()
            malloc_zone_statistics(nil, &statistics)
            var information = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            let result = withUnsafeMutablePointer(to: &information) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { integers in
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), integers, &count)
                }
            }
            return Memory(allocatedBytes: Int(statistics.size_in_use), footprintBytes: result == KERN_SUCCESS ? Int(information.phys_footprint) : 0)
        }
    }

    private let index: VaultIndex
    private let definitions: [(sourceText: String, definition: BaseDefinition)]
    private let context: VaultPath
    private let clock = ContinuousClock()

    static func run() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("GraphiteBasesBenchmark-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) } // A temporary folder the system clears anyway.
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        for batchStart in stride(from: 0, to: fileCount, by: 64) {
            try await index.update(try (batchStart..<min(batchStart + 64, fileCount)).map { number in try file(number) }, generation: "benchmark")
        }
        let context = try VaultPath(embeddingNote)
        let embeddingFile = IndexedFile(path: context, size: 400, modified: startDate, markdown: "---\ncity: City 3\n---\n# Going out\n")
        try await index.update([embeddingFile], generation: "benchmark")
        let definitions = try baseTexts.map { text in (sourceText: text, definition: try BaseDefinition.parse(text)) }
        let benchmark = BasesOfOneNoteBenchmark(index: index, definitions: definitions, context: context)
        print("Made-up vault: \(fileCount) files, \(tagCount) tags, \(baseTexts.count) bases in one note")
        try await benchmark.measureTimes()
        try await benchmark.measureMemory()
    }

    // MARK: The made-up vault

    private static let startDate = Date(timeIntervalSince1970: 1_790_000_000)

    private static func file(_ number: Int, rating: Int? = nil, bodyEdition: Int = 0) throws -> IndexedFile {
        let modified = startDate.addingTimeInterval(Double(number) + Double(bodyEdition) * 100_000)
        if number % pictureInterval == 0 {
            return IndexedFile(path: try VaultPath("Attachments/Picture \(number).png"), size: 200_000 + number, modified: modified, markdown: nil)
        }
        let city = "City \(number / 20 % cityCount)", person = "Person \(number % personCount)"
        let kind: String, folder: String, name: String
        switch number % 20 {
        case 1, 2: (kind, folder, name) = ("restaurant", "Places/Restaurants", "Restaurant \(number)")
        case 3: (kind, folder, name) = ("hotel", "Places/Hotels", "Hotel \(number)")
        case 4 where number / 20 < personCount: (kind, folder, name) = ("person", "People", "Person \(number / 20)")
        default: (kind, folder, name) = ("lecture", "Courses/Course \(number % 100)", "Lecture \(number)")
        }
        let text = """
            ---
            type: \(kind)
            status: \(number % 3 == 0 ? "open" : "done")
            rating: \(rating ?? (number + number / 20) % 5)
            city: \(city)
            person: "[[\(person)]]"
            cover: "[[Picture \(number / pictureInterval * pictureInterval).png]]"
            coordinates: ["\(Double(number % 90)).5", "\(Double(number % 180)).25"]
            created: 2026-0\(number % 9 + 1)-1\(number % 9)
            ---
            # \(name)

            \(String(repeating: "Notes about \(city) and what \(person) said. ", count: 12 + bodyEdition)) #tag-\(number % tagCount) #group/\(number % 60)

            See [[Lecture \(number + 20)]], [[Restaurant \(number / 20 * 20 + 1)]] and ![[Picture \(number / pictureInterval * pictureInterval).png]].
            """
        return IndexedFile(path: try VaultPath("\(folder)/\(name).md"), size: text.utf8.count, modified: modified, markdown: text)
    }

    /// Eleven bases the index narrows to a few hundred notes, two that ask about links, and one whose filter the index
    /// cannot answer, so every file is a candidate.
    private static let baseTexts: [String] = (0..<8).map { number in
        """
        filters:
          and:
            - type == "restaurant"
            - city == "City \(number * 5 + 1)" || city == "City \(number * 5 + 2)"
        views:
          - type: table
            name: Table
            order: [file.name, note.city, note.rating, note.status, note.created]
            sort: [{property: note.rating, direction: DESC}]
        """
    } + [
        """
        filters: type == "hotel"
        views:
          - type: cards
            name: Cards
            image: note.cover
            order: [file.name, note.city, note.rating]
        """,
        """
        filters: type == "restaurant" && rating >= 3
        views:
          - type: map
            name: Map
            coordinates: note.coordinates
            order: [file.name, note.city]
        """,
        """
        filters: file.hasTag("group/7")
        views:
          - type: table
            name: Tagged
            order: [file.name, file.tags, note.status]
        """,
        """
        filters: type == "person"
        formulas:
          mentions: file.backlinks.length
        views:
          - type: table
            name: People
            order: [file.name, formula.mentions, note.city]
        """,
        """
        filters: type == "person"
        formulas:
          average: file.backlinks.map(value.asFile()).filter(value).filter(list(value.properties.person).contains(file)).map(value.properties.rating).mean()
        views:
          - type: table
            name: Averages
            order: [file.name, formula.average]
        """,
        """
        filters: file.name.contains("Lecture 1") && status != "open"
        views:
          - type: table
            name: Recent
            order: [file.name, note.status, note.rating]
            limit: 50
        """
    ]

    // MARK: Running the bases

    private func run(_ base: (sourceText: String, definition: BaseDefinition), reusing previousRecords: LoadedBaseRecords) async throws -> HeldBase {
        let contents = BaseRecordContents(baseSourceText: base.sourceText, viewTypes: base.definition.views.map(\.type))
        let provider = index.baseRecordProvider(contents: contents)
        let environment = BaseEvaluationEnvironment(now: Self.startDate, calendar: BaseDateFormatting.displayCalendar, declaredTypes: [:])
        let thisRecord = try await index.baseRecord(at: context)
        let view = base.definition.views[0]
        let prefilter = BaseRecordPrefilter.extract(from: [base.definition.filters, view.filters].compactMap { filter in filter }, definition: base.definition,
                                                    environment: environment, thisRecord: thisRecord, provider: provider)
        let engine = BaseQueryEngine(definition: base.definition, environment: environment, thisRecord: thisRecord, provider: provider)
        let filters = [base.definition.filters, view.filters].compactMap { filter in filter }
        let (batch, loadedRecords) = try await index.baseRecords(matching: prefilter, contents: contents, reusing: previousRecords,
                                                                 conditions: BaseFilterConditions(filters: filters, engine: engine))
        _ = try await index.basePropertyKeys(of: batch, limit: Self.maximumPropertyKeys)
        let (result, filesLeftOut) = engine.runNamingFilesLeftOut(viewIndex: 0, records: batch.records)
        try provider.throwIfLookupFailed()
        guard result.displayedCount > 0, result.problems.isEmpty else { throw UnexpectedResult(viewName: view.name, problems: "\(result.problems)") }
        return HeldBase(result: result, loadedRecords: loadedRecords.lettingGo(of: filesLeftOut))
    }

    /// Every base at once, as a note's embeds start.
    /// - Returns: What the bases hold, and when the first and the last of them finished.
    private func runEveryBase(reusing heldBases: [HeldBase]? = nil) async throws -> (held: [HeldBase], first: Double, last: Double) {
        let start = clock.now
        return try await withThrowingTaskGroup(of: (Int, HeldBase, Double).self) { group in
            for (position, base) in definitions.enumerated() {
                let previousRecords = heldBases?[position].loadedRecords ?? LoadedBaseRecords()
                group.addTask(priority: .userInitiated) {
                    let held = try await run(base, reusing: previousRecords)
                    return (position, held, GraphiteBenchmarks.milliseconds(start.duration(to: clock.now)))
                }
            }
            var finished: [(Int, HeldBase, Double)] = []
            for try await base in group { finished.append(base) }
            let times = finished.map(\.2).sorted()
            return (finished.sorted { left, right in left.0 < right.0 }.map(\.1), times[0], times[times.count - 1])
        }
    }

    // MARK: Times

    private func measureTimes() async throws {
        for isScanning in [false, true] {
            let scan = isScanning ? Task(priority: .utility) { try await writeAsAScanDoes() } : nil
            var firstLoads: [(first: Double, last: Double)] = [], runsAfterASave: [(first: Double, last: Double)] = []
            for sample in 0..<Self.sampleCount {
                let load = try await runEveryBase()
                firstLoads.append((load.first, load.last))
                // One restaurant of the first table saved with another rating, then its row read into the index, as a save does.
                try await index.update([try Self.file(6_421, rating: sample % 5, bodyEdition: sample + 1)], generation: "benchmark")
                let rerun = try await runEveryBase(reusing: load.held)
                runsAfterASave.append((rerun.first, rerun.last))
            }
            scan?.cancel()
            _ = await scan?.result
            let state = isScanning ? "a scan writing" : "no scan"
            printTimes("First load, \(state)", firstLoads)
            printTimes("Run after a save, \(state)", runsAfterASave)
        }
    }

    private func printTimes(_ name: String, _ samples: [(first: Double, last: Double)]) {
        func median(_ values: [Double]) -> String { String(format: "%.0f", GraphiteBenchmarks.percentile(50, ofAscending: values.sorted())) }
        let slowest = String(format: "%.0f", samples.map(\.last).max() ?? 0)
        print("\(name): first base after \(median(samples.map(\.first))) ms, all bases after \(median(samples.map(\.last))) ms"
              + " (median of \(samples.count); slowest \(slowest) ms)")
    }

    /// The writes of a scan that finds its files changed: 64 lectures a transaction, until cancelled.
    private func writeAsAScanDoes() async throws {
        var edition = 100
        while !Task.isCancelled {
            for batchStart in stride(from: 10_000, to: 30_000, by: 64) where !Task.isCancelled {
                let files = try (batchStart..<batchStart + 64).map { number in try Self.file(number, bodyEdition: edition % 7) }
                try await index.update(files, generation: "benchmark")
            }
            edition += 1
        }
    }

    // MARK: Memory

    private func measureMemory() async throws {
        let before = Memory.now()
        var heldBases: [HeldBase]? = try await runEveryBase().held
        let withBases = Memory.now()
        let recordCount = heldBases?.reduce(0) { total, held in total + held.loadedRecords.recordCount } ?? 0
        let rowCount = heldBases?.reduce(0) { total, held in total + held.result.displayedCount } ?? 0
        let largestRecordCount = heldBases?.map(\.loadedRecords.recordCount).max() ?? 0
        print("Held by the 14 bases: \(megabytes(withBases.allocatedBytes - before.allocatedBytes)), \(rowCount) rows"
              + " and \(recordCount) records (\(largestRecordCount) in the largest)")
        let results = heldBases?.map(\.result)
        heldBases = nil
        let withResults = Memory.now()
        print("  of it the results: \(megabytes(withResults.allocatedBytes - before.allocatedBytes));"
              + " the loaded records: \(megabytes(withBases.allocatedBytes - withResults.allocatedBytes))")
        try withExtendedLifetime(results) {
            let provider = index.baseRecordProvider
            let person = try VaultPath("People/Person 1.md")
            for _ in 0...BaseIndexRecordProvider.lookupsBeforeLoadingLinks { _ = provider.backlinks(to: person) }
            let withLinks = Memory.now()
            print("The vault's names and links, loaded once: \(megabytes(withLinks.allocatedBytes - withResults.allocatedBytes))")
            withExtendedLifetime(provider) {}
        }
        let peak = try await highestMemoryDuring { _ = try await runEveryBase() }
        print("Highest while the 14 bases load: \(megabytes(peak.allocatedBytes - before.allocatedBytes)) allocated;"
              + " footprint \(megabytes(peak.footprintBytes)) (\(megabytes(before.footprintBytes)) before)")
        try await Task.sleep(for: .seconds(15))
        print("15 s after a load, nothing held: \(megabytes(Memory.now().allocatedBytes - before.allocatedBytes))")
    }

    private func highestMemoryDuring(_ work: () async throws -> Void) async throws -> Memory {
        let highest = HighestMemory()
        let sampler = Thread {
            while !highest.isDone {
                highest.record(Memory.now())
                usleep(2_000)
            }
        }
        sampler.start()
        defer { highest.finish() }
        try await work()
        return highest.memory
    }

    /// The highest memory a sampling thread saw.
    private final class HighestMemory: Sendable {
        private struct State {
            var allocatedBytes = 0
            var footprintBytes = 0
            var isDone = false
        }

        private let state = Mutex(State())
        var isDone: Bool { state.withLock { state in state.isDone } }
        var memory: Memory { state.withLock { state in Memory(allocatedBytes: state.allocatedBytes, footprintBytes: state.footprintBytes) } }

        func record(_ memory: Memory) {
            state.withLock { state in
                state.allocatedBytes = max(state.allocatedBytes, memory.allocatedBytes)
                state.footprintBytes = max(state.footprintBytes, memory.footprintBytes)
            }
        }

        func finish() {
            state.withLock { state in state.isDone = true }
        }
    }

    private func megabytes(_ bytes: Int) -> String {
        String(format: "%.1f MB", Double(bytes) / 1_048_576)
    }
}
