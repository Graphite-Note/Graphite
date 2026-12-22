/**
 * File: VaultWorkBenchmark.swift
 * ------------------------------
 * Layer: Benchmarks
 * Description: Times what an open vault asks of its index as a person works: bases with link columns, one and several
 *              of a note, a save, and the reads behind links, tags and properties, over notes with properties and links.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

/// A made-up vault of notes with properties, tags, aliases and links, and the reads and writes timed on it.
struct VaultWorkBenchmark {
    static let argument = "work"
    /// Folders the notes are spread over; a base shows one of them.
    static let folderCount = 60
    /// Bases one note embeds.
    static let embeddedBaseCount = 14
    static let sampleCount = 7
    private static let paragraph = "Sampling a signal keeps what lies under half the rate, and folds the rest back over it. "

    enum Failure: Error {
        /// A base that finds nothing would report a fast time for no work.
        case baseWithoutRows
    }

    let index: VaultIndex
    let noteCount: Int

    init(directory: URL, noteCount: Int) async throws {
        index = try VaultIndex(databaseURL: directory.appendingPathComponent("work.sqlite"))
        self.noteCount = noteCount
        let icons = try stride(from: 0, to: 24, by: 8).map { number in
            IndexedFile(path: try VaultPath("Icons/Icon \(number).png"), size: 1, modified: .now, markdown: nil)
        }
        try await index.update(icons, generation: "benchmark")
        for batchStart in stride(from: 0, to: noteCount, by: 64) {
            let files = try (batchStart..<min(batchStart + 64, noteCount)).map { number in try file(number: number, revision: 0) }
            try await index.update(files, generation: "benchmark")
        }
    }

    private func path(ofNote number: Int) throws -> VaultPath {
        try VaultPath("Folder \(number % Self.folderCount)/Part \(number % 7)/Note \(number).md")
    }

    private func file(number: Int, revision: Int) throws -> IndexedFile {
        let linkedNumbers = [number + 1, number * 7, number / 2].map { linkedNumber in linkedNumber % noteCount }
        let text = """
            ---
            type: \(number.isMultiple(of: 3) ? "lecture" : "paper")
            rating: \(number % 5)
            author: "[[Note \(number / 10)]]"
            aliases: [Alias \(number)]
            tags: [course/part\(number % 300), reading]
            icon: \(number.isMultiple(of: 8) ? "\"[[Icon \(number % 24).png]]\"" : "📚")
            location: "\(number % 80), \(number % 170)"
            ---
            # Note \(number)

            \(String(repeating: Self.paragraph, count: 12))
            See [[Note \(linkedNumbers[0])]], [[Part \(linkedNumbers[1] % 7)/Note \(linkedNumbers[1])]] and [[Alias \(linkedNumbers[2])]].
            Revision \(revision).
            """
        return IndexedFile(path: try path(ofNote: number), size: text.utf8.count + revision, modified: .now, markdown: text)
    }

    /// The rows of one run of a base of one folder, with a column answered by `formula`.
    private func runBase(folderNumber: Int, formula: String) async throws -> Int {
        try await runBase(filter: "file.inFolder(\"Folder \(folderNumber)\")", formula: formula)
    }

    private func runBase(filter: String, formula: String) async throws -> Int {
        let definition = try BaseDefinition.parse("""
            filters: \(filter)
            formulas:
              answer: \(formula)
            views:
              - type: table
                name: Table
                order: [file.name, note.rating, formula.answer]
            """)
        let environment = BaseEvaluationEnvironment(now: .now, calendar: .current, declaredTypes: [:])
        let thisRecord = BaseFileRecord(path: try VaultPath("Library.base"), size: 0, createdDate: .now, modifiedDate: .now)
        let filters = [definition.filters].compactMap { filter in filter }
        let provider = index.baseRecordProvider
        let prefilter = BaseRecordPrefilter.extract(from: filters, definition: definition, environment: environment, thisRecord: thisRecord, provider: provider)
        let batch = try await index.baseRecords(matching: prefilter)
        _ = try await index.basePropertyKeys(of: batch, limit: 500)
        let engine = BaseQueryEngine(definition: definition, environment: environment, thisRecord: thisRecord, provider: provider)
        let rowCount = engine.run(viewIndex: 0, records: batch.records).rows.count
        try provider.throwIfLookupFailed()
        return rowCount
    }

    private func runBases(count: Int, formula: String) async throws {
        try await withThrowingTaskGroup(of: Int.self) { group in
            for folderNumber in 0..<count {
                group.addTask(priority: .userInitiated) { try await runBase(folderNumber: folderNumber, formula: formula) }
            }
            for try await rowCount in group where rowCount == 0 { throw Failure.baseWithoutRows }
        }
    }

    private func measure(_ name: String, _ work: () async throws -> Void) async throws {
        let clock = ContinuousClock()
        var durations: [Double] = []
        for _ in 0..<Self.sampleCount {
            let start = clock.now
            try await work()
            durations.append(GraphiteBenchmarks.milliseconds(start.duration(to: clock.now)))
        }
        durations.sort()
        let median = GraphiteBenchmarks.percentile(50, ofAscending: durations)
        print("\(name): min \(durations[0]) ms; p50 \(median) ms; max \(durations[durations.count - 1]) ms")
    }

    func run() async throws {
        print("Vault work, \(noteCount) notes with properties and links")
        try await measure("Base, no links") { try await runBases(count: 1, formula: "note.rating + 1") }
        try await measure("Base, backlinks column") { try await runBases(count: 1, formula: "file.backlinks.length") }
        for filter in ["file.name.contains(\"Note 77\")", "file.mtime < now() - \"7 days\""] {
            try await measure("Base, \(filter)") { _ = try await runBase(filter: filter, formula: "note.rating + 1") }
        }
        try await measure("\(Self.embeddedBaseCount) bases, no links") { try await runBases(count: Self.embeddedBaseCount, formula: "note.rating + 1") }
        try await measure("\(Self.embeddedBaseCount) bases, backlinks column") {
            try await runBases(count: Self.embeddedBaseCount, formula: "file.backlinks.length")
        }
        var revision = 0
        try await measure("Save of one note") {
            revision += 1
            try await index.update([try file(number: 5, revision: revision)], generation: "save")
        }
        let source = try path(ofNote: 5)
        try await measure("Link by name") { _ = try await index.resolve("Note 77", from: source) }
        try await measure("Link by partial path") { _ = try await index.resolve("Part 0/Note 77", from: source) }
        try await measure("Backlinks of a note") { _ = try await index.backlinks(to: source) }
        try await measure("Nested tags") { _ = try await index.nestedTagCounts() }
        try await measure("Property names") { _ = try await index.propertyUsages() }
        try await measure("Quick switcher, note 7") { _ = try await index.quickSwitcherMatches(for: "note 7") }
        try await measure("Quick switcher, n") { _ = try await index.quickSwitcherMatches(for: "n") }
        try await measure("Search, sampling") { _ = try await index.search("sampling") }
        try await measure("Search, sig") { _ = try await index.search("sig") }
        try await measure("Names for the file tree's filter") {
            _ = FileTreeNameIndex(entries: try await index.fileEntries(), sortOrder: .alphabetical)
        }
        try await measure("Note icons") { _ = try await index.noteIcons() }
        try await measure("Places of the map") { _ = try await index.placedNotes() }
        try await measure("Headings, note 77") { _ = try await index.quickSwitcherHeadings(for: "note 77") }
        try await measure("Unlinked mentions, one page") { _ = try await index.search("content:\"Note 77\"", limit: 200) }
        try await measure("Folders named part") { _ = try await index.folderResults(for: "folder:part") }
        try await measure("Notes embedding a note") { _ = try await index.notesEmbedding([source], throughLevels: 3) }
        try await measure("Graph") { _ = try await index.linkGraph() }
        let graph = try await index.linkGraph()
        print("Graph: \(graph.nodes.count) nodes, \(graph.edges.count) links") // The same before and after a change that only makes it quicker.
    }
}
