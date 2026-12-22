/**
 * File: VaultScanBenchmark.swift
 * ------------------------------
 * Layer: Benchmarks
 * Description: Times the scans of a made-up vault on the disk: the first one, which reads every note, and the ones each
 *              opening of the vault makes, which find nothing or a few notes changed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

/// A made-up vault of files on the disk, and the index's scans of it.
struct VaultScanBenchmark {
    static let argument = "scan"
    static let folderCount = 60
    static let sampleCount = 5
    /// Notes written again before each scan that finds changes.
    static let changedNoteCount = 20

    enum Failure: Error {
        case unexpectedReport(discoveredFiles: Int, updatedFiles: Int, expectedUpdates: Int)
    }

    let directory: URL
    let noteCount: Int
    private var vault: URL { directory.appendingPathComponent("Vault") }

    private func location(ofNote number: Int) -> URL {
        vault.appendingPathComponent("Folder \(number % Self.folderCount)/Part \(number % 7)/Note \(number).md")
    }

    /// A note of about 3,000 characters with headings, lists, math, a table, tags and links.
    private func text(ofNote number: Int, revision: Int) -> String {
        let sections = (1...4).map { section in
            """
            ## Section \(section)

            Sampling a signal keeps what lies under half the rate, and folds the rest back over it. See [[Note \((number * section + 1) % noteCount)]] and \
            [the lecture](../Part%20\(section)/Note%20\((number + 7 * section) % noteCount).md) for $x_\(section)[n] = x(nT)$.

            - A first point with **bold** text and `code` #course/part\(number % 300)
            - [ ] A task to do before [[Part \(section)/Note \((number + section) % noteCount)|the exam]]
                1. A step inside it, with a [web page](https://example.com/\(number))

            | Rate | Kept |
            | --- | --- |
            | \(number) Hz | \(number / 2) Hz |

            $$
            X(f) = \\sum_n x[n] e^{-2 \\pi i f n T}
            $$

            > [!note] A remark
            > Folding happens before the samples are taken, so no filter after them can undo it.

            """
        }
        return """
            ---
            type: \(number.isMultiple(of: 3) ? "lecture" : "paper")
            rating: \(number % 5)
            author: "[[Note \(number / 10)]]"
            aliases: [Alias \(number)]
            tags: [course/part\(number % 300), reading]
            ---
            # Note \(number)

            \(sections.joined(separator: "\n"))
            Revision \(revision).
            """
    }

    private func writeVault() throws {
        for folder in 0..<Self.folderCount {
            for part in 0..<7 {
                try FileManager.default.createDirectory(at: vault.appendingPathComponent("Folder \(folder)/Part \(part)"), withIntermediateDirectories: true)
            }
        }
        for number in 0..<noteCount { try Data(text(ofNote: number, revision: 0).utf8).write(to: location(ofNote: number)) }
    }

    func run() async throws {
        try writeVault()
        let clock = ContinuousClock()
        print("Scans of a vault of \(noteCount) notes on the disk")
        func scan(_ index: VaultIndex, expectedUpdates: Int) async throws -> Double {
            let start = clock.now
            let report = try await index.reconcile(root: vault)
            let duration = GraphiteBenchmarks.milliseconds(start.duration(to: clock.now))
            guard report.discoveredFiles == noteCount, report.updatedFiles == expectedUpdates, report.failedPaths.isEmpty else {
                throw Failure.unexpectedReport(discoveredFiles: report.discoveredFiles, updatedFiles: report.updatedFiles, expectedUpdates: expectedUpdates)
            }
            return duration
        }
        var firstScans: [Double] = []
        for sample in 0..<2 {
            let index = try VaultIndex(databaseURL: directory.appendingPathComponent("first-\(sample).sqlite"))
            firstScans.append(try await scan(index, expectedUpdates: noteCount))
        }
        print("First scan: \(firstScans[0]) and \(firstScans[1]) ms")
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("first-0.sqlite"))
        func report(_ name: String, _ durations: [Double]) {
            let sorted = durations.sorted()
            print("\(name): min \(sorted[0]) ms; p50 \(GraphiteBenchmarks.percentile(50, ofAscending: sorted)) ms; max \(sorted[sorted.count - 1]) ms")
        }
        var unchangedScans: [Double] = []
        for _ in 0..<Self.sampleCount { unchangedScans.append(try await scan(index, expectedUpdates: 0)) }
        report("Scan, nothing changed", unchangedScans)
        var changedScans: [Double] = []
        for sample in 1...Self.sampleCount {
            for number in 0..<Self.changedNoteCount {
                try Data(text(ofNote: number * 31 % noteCount, revision: sample * 1_000_003).utf8).write(to: location(ofNote: number * 31 % noteCount))
            }
            changedScans.append(try await scan(index, expectedUpdates: Self.changedNoteCount))
        }
        report("Scan, \(Self.changedNoteCount) notes changed", changedScans)
        let graph = try await index.linkGraph()
        print("Graph: \(graph.nodes.count) nodes, \(graph.edges.count) links") // The same before and after a change that only makes it quicker.
    }
}
