/**
 * File: main.swift
 * ----------------
 * Layer: Benchmarks
 * Description: Times a made-up vault of N notes: indexing, search, the graph read,
 *              a note's local graph against the whole-vault filter, and the graph layout; `bases`
 *              times a note of 14 embedded bases instead (BasesOfOneNoteBenchmark.swift), `gallery` one gallery
 *              of notes with covers (BaseGalleryBenchmark.swift), `everyfile` a base over the whole vault
 *              (BaseWholeVaultBenchmark.swift), and `work [N]` what an open vault asks of its index (VaultWorkBenchmark.swift).
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

@main
struct GraphiteBenchmarks {
    static let defaultRecordCount = 10_000
    static let allowedRecordCounts = 1...1_000_000
    /// Results `VaultIndex.search` returns on its first page.
    static let searchPageSize = 50
    static let usage = "Usage: GraphiteBenchmarks [record count, a whole number from 1 to 1000000; default 10000]"
        + " | bases | gallery | everyfile | work [record count] | scan [record count]"

    /// A query timed against the synthetic notes, with the notes it must find, so a query
    /// that silently stops matching cannot report a fast time.
    struct TimedQuery {
        let text: String
        let matchesNote: @Sendable (_ noteNumber: Int) -> Bool
    }

    // Queries the index answers alone, and ones whose candidates are checked one by one.
    // Words few notes or none contain are as slow as reading every file in name order.
    static let timedQueries: [TimedQuery] = [
        TimedQuery(text: "nowhere") { _ in false },
        TimedQuery(text: "file:nowhere") { _ in false },
        // Names containing the phrase lead (Lecture 4242 and 42420 to 42429); 4243 links 4242.
        TimedQuery(text: "\"Lecture 4242\"") { noteNumber in String(noteNumber).hasPrefix("4242") || noteNumber == 4_243 },
        // In the name and the text of every note: the names that lead are chosen from all of them.
        TimedQuery(text: "Lecture") { _ in true },
        TimedQuery(text: "-quantization") { _ in false },
        TimedQuery(text: "quantization OR nothing") { _ in true },
        TimedQuery(text: "path:\"Course 7/\" sampling") { noteNumber in noteNumber % 100 == 7 },
        TimedQuery(text: "\"sampling theorem\"") { _ in true },
        TimedQuery(text: "line:(quantization sampling)") { _ in true },
        TimedQuery(text: "line:(quantization engineering)") { _ in true },
        // A note's text names its own lecture and links the one before it.
        TimedQuery(text: "/Lecture 9\\d+/") { noteNumber in
            isNineFollowedByDigits(noteNumber) || isNineFollowedByDigits(max(0, noteNumber - 1))
        }
    ]

    static func main() async throws {
        if Array(CommandLine.arguments.dropFirst()) == [BasesOfOneNoteBenchmark.argument] { return try await BasesOfOneNoteBenchmark.run() }
        if try await timeWorkOrScans() { return }
        guard let requestedCount = recordCount(fromArguments: Array(CommandLine.arguments.dropFirst())) else {
            FileHandle.standardError.write(Data((usage + "\n").utf8))
            exit(EX_USAGE)
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("GraphiteBenchmark-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        let clock = ContinuousClock()
        let started = clock.now
        for batchStart in stride(from: 0, to: requestedCount, by: 64) {
            var files: [IndexedFile] = []
            for noteNumber in batchStart..<min(batchStart + 64, requestedCount) {
                let path = try VaultPath("Course \(noteNumber % 100)/Lecture \(noteNumber).md")
                files.append(IndexedFile(path: path, size: 200, modified: .now, markdown: "# Lecture \(noteNumber)\n\nQuantization signal processing sampling theorem. #engineering\n\nSee [[Lecture \(max(0, noteNumber - 1))]]."))
            }
            try await index.update(files, generation: "benchmark")
        }
        let indexingDuration = started.duration(to: clock.now)
        var searchDurations: [Double] = []
        for _ in 0..<100 {
            let searchStart = clock.now
            let results = try await index.search("quantization").results
            guard results.count == min(searchPageSize, requestedCount) else { throw GraphiteError.invalidFile("Unexpected search count.") }
            searchDurations.append(milliseconds(searchStart.duration(to: clock.now)))
        }
        searchDurations.sort()
        print("Synthetic index records: \(requestedCount)")
        print("Indexing: \(indexingDuration)")
        for query in timedQueries {
            let expectedCount = min(searchPageSize, (0..<requestedCount).count(where: query.matchesNote))
            var durations: [Double] = []
            for _ in 0..<10 {
                let queryStart = clock.now
                let resultCount = try await firstResultCount(for: query.text, in: index)
                durations.append(milliseconds(queryStart.duration(to: clock.now)))
                guard resultCount == expectedCount else {
                    throw GraphiteError.invalidFile("Search \(query.text) found \(resultCount) results; expected \(expectedCount).")
                }
            }
            durations.sort()
            print("Search \(query.text): p50 \(percentile(50, ofAscending: durations)) ms; max \(percentile(100, ofAscending: durations)) ms")
        }
        print("Search p50: \(percentile(50, ofAscending: searchDurations)) ms; p95: \(percentile(95, ofAscending: searchDurations)) ms")
        // The quick switcher ranks up to 3,000 names a keystroke: one letter, a name, and none.
        for query in ["l", "lec 4242", "zzzq"] {
            var durations: [Double] = []
            for _ in 0..<10 {
                let queryStart = clock.now
                _ = try await index.quickSwitcherMatches(for: query)
                durations.append(milliseconds(queryStart.duration(to: clock.now)))
            }
            durations.sort()
            print("Quick switcher \(query): p50 \(percentile(50, ofAscending: durations)) ms; max \(percentile(100, ofAscending: durations)) ms")
        }
        // The graph view reads every link and resolves each once per folder.
        let graphStart = clock.now
        let graph = try await index.linkGraph()
        print("Graph: \(graph.nodes.count) nodes, \(graph.edges.count) links in \(graphStart.duration(to: clock.now))")
        measureLocalGraph(graph, recordCount: requestedCount)
        measureLayout(graph)
        print("This measures an index on this Mac, not iPad/cloud/PDF performance.")
    }

    /// How many results a search shows at first. On a busy Mac a page of candidates checked one by one ends at its time
    /// limit before it is full, and the next one goes on, as in the search panel.
    private static func firstResultCount(for query: String, in index: VaultIndex) async throws -> Int {
        var page = try await index.search(query)
        var resultCount = page.results.count
        while resultCount < searchPageSize, let continuation = page.continuation {
            page = try await index.search(query, after: continuation)
            resultCount += page.results.count
        }
        return min(resultCount, searchPageSize)
    }

    /// Runs the benchmark of a vault's work, its scans or a gallery when the arguments name one.
    private static func timeWorkOrScans() async throws -> Bool {
        let argument = CommandLine.arguments.dropFirst().first
        if argument == VaultWorkBenchmark.argument {
            try await timeInATemporaryFolder { directory, count in try await VaultWorkBenchmark(directory: directory, noteCount: count).run() }
        } else if argument == VaultScanBenchmark.argument {
            try await timeInATemporaryFolder { directory, count in try await VaultScanBenchmark(directory: directory, noteCount: count).run() }
        } else if argument == BaseGalleryBenchmark.argument {
            try await BaseGalleryBenchmark.run()
        } else if argument == BaseWholeVaultBenchmark.argument {
            try await BaseWholeVaultBenchmark.run()
        } else {
            return false
        }
        return true
    }

    /// `work [record count]`, what an open vault asks of its index, and `scan [record count]`, its scans of the disk.
    private static func timeInATemporaryFolder(_ run: @Sendable (_ directory: URL, _ noteCount: Int) async throws -> Void) async throws {
        guard let requestedCount = recordCount(fromArguments: Array(CommandLine.arguments.dropFirst(2))) else {
            FileHandle.standardError.write(Data((usage + "\n").utf8))
            exit(EX_USAGE)
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("GraphiteBenchmark-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) } // A temporary folder.
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try await run(directory, requestedCount)
    }

    private static func measureLayout(_ graph: LinkGraph) {
        let clock = ContinuousClock()
        var layout = GraphLayout(graph: graph)
        let layoutStart = clock.now
        for _ in 0..<10 { layout.step() }
        print("Graph layout: 10 steps in \(layoutStart.duration(to: clock.now))")
    }

    /// Compare ordered results for five notes spread through the same graph. Exclude
    /// the cost of reading the graph from both measurements.
    private static func measureLocalGraph(_ graph: LinkGraph, recordCount: Int) {
        let filters = GraphFilterOptions(showsTags: true)
        let options = LocalGraphOptions()
        let clock = ContinuousClock()
        var previousDurations: [Double] = []
        var localDurations: [Double] = []
        for sample in 0..<5 {
            let number = sample * (recordCount - 1) / 4
            let center = "Course \(number % 100)/Lecture \(number).md"
            let start = clock.now
            let previous = graph.filtered(by: filters).neighborhood(of: center, options: options)
            let middle = clock.now
            let local = graph.localGraph(of: center, filters: filters, options: options)
            let end = clock.now
            guard previous == local else {
                FileHandle.standardError.write(Data("Different local graph for \(center).\n".utf8))
                exit(EXIT_FAILURE)
            }
            previousDurations.append(milliseconds(start.duration(to: middle)))
            localDurations.append(milliseconds(middle.duration(to: end)))
        }
        print("Local graph median, whole vault first: \(percentile(50, ofAscending: previousDurations.sorted())) ms")
        print("Local graph median, direct links first: \(percentile(50, ofAscending: localDurations.sorted())) ms")
    }

    /// The record count the arguments ask for: the default without an argument, nil for
    /// anything that is not one whole number in `allowedRecordCounts` (such as "100k").
    static func recordCount(fromArguments arguments: [String]) -> Int? {
        guard let argument = arguments.first else { return defaultRecordCount }
        guard arguments.count == 1, let count = Int(argument), allowedRecordCounts.contains(count) else { return nil }
        return count
    }

    /// The nearest-rank percentile: the smallest sample that at least `percent` percent of
    /// the samples do not exceed. For 100 samples, p95 is the 95th smallest.
    static func percentile(_ percent: Int, ofAscending sortedSamples: [Double]) -> Double {
        precondition(!sortedSamples.isEmpty && (1...100).contains(percent), "Percentiles need samples and a percent from 1 to 100.")
        let rank = (percent * sortedSamples.count + 99) / 100
        return sortedSamples[rank - 1]
    }

    static func milliseconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15
    }

    /// Whether the number is written as a 9 followed by at least one more digit, the notes
    /// `/Lecture 9\d+/` finds.
    static func isNineFollowedByDigits(_ number: Int) -> Bool {
        let digits = String(number)
        return digits.count >= 2 && digits.hasPrefix("9")
    }
}
