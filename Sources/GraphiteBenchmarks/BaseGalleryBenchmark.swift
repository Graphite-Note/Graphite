/**
 * File: BaseGalleryBenchmark.swift
 * --------------------------------
 * Layer: Benchmarks
 * Description: Times one gallery embedded in a note, whose cards take their covers from the pictures their notes embed,
 *              over a made-up vault of 68,000 files, most of them pictures and PDFs.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

/// `GraphiteBenchmarks gallery`: the base of a course's page, run as `BaseDocumentModel.runQuery` runs it. Before each
/// run a note is saved with another link, so the names and links the bases share are as old as when a note is opened.
struct BaseGalleryBenchmark {
    static let argument = "gallery"
    private static let fileCount = 68_000
    private static let noteCount = 3_500
    private static let linksPerNote = 12
    private static let notesPerCourse = 100
    private static let sampleCount = 9
    private static let startDate = Date(timeIntervalSince1970: 1_790_000_000)
    private static let embeddingNote = "Course 1/Course 1.md"
    private static let baseText = #"""
        filters:
          and:
            - 'file.inFolder("Course 1")'
            - 'file.ext == "md"'
            - 'note.kind != "course"'
            - 'formula.group != "Hidden"'
        formulas:
          group: 'if(note.kind, note.kind, if(/\.transcript\.md$|(^|\/)(LaTeX|Old|attachments)\//i.matches(file.path), "Hidden", \#
                  if(/^[^\/]+\/exercises\//i.matches(file.path), "Exercise", "Lesson")))'
          cover: 'if(note.cover, note.cover, file.embeds.filter(/\.(png|jpe?g|gif|webp|svg|avif)/i.matches(value.toString()))[0])'
          topic: 'if(note.topic, note.topic, note.title)'
        views:
          - type: cards
            name: Lessons
            filters:
              and:
                - 'formula.group == "Lesson"'
            order: [file.name, formula.topic]
            sort: [{property: file.path, direction: ASC}]
            image: formula.cover
        """#

    private struct UnexpectedResult: Error {
        let cardCount: Int
        let coverCount: Int
        let problems: [String]
    }

    static func run() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("GraphiteBaseGalleryBenchmark-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) } // A temporary folder the system clears anyway.
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        for batchStart in stride(from: 0, to: fileCount, by: 500) {
            try await index.update(try (batchStart..<min(batchStart + 500, fileCount)).map { number in try file(number) }, generation: "benchmark")
        }
        let definition = try BaseDefinition.parse(baseText)
        print("Made-up vault: \(fileCount) files, \(noteCount) notes, a gallery of \(notesPerCourse) cards")
        var gallerySamples: [Double] = [], lookupSamples: [Double] = [], repeatedSamples: [Double] = []
        for sample in 1...sampleCount {
            try await index.update([try file(noteCount - 1, edition: sample)], generation: "benchmark")
            lookupSamples.append(try timeOneLookup(in: index, sample: sample))
            gallerySamples.append(try await timeGallery(definition, in: index))
            repeatedSamples.append(try await timeGallery(definition, in: index))
        }
        printTimes("Gallery, as a note is opened", gallerySamples)
        printTimes("Gallery, run again at once", repeatedSamples)
        printTimes("One cover looked up in the index", lookupSamples)
    }

    // MARK: The made-up vault

    private static func file(_ number: Int, edition: Int = 0) throws -> IndexedFile {
        let modified = startDate.addingTimeInterval(Double(number) + Double(edition) * 100_000)
        guard number < noteCount else {
            let fileExtension = number.isMultiple(of: 6) ? "pdf" : "png"
            return IndexedFile(path: try VaultPath("Course \(number % 35)/attachments/Figure \(number).\(fileExtension)"), size: 200_000 + number,
                               modified: modified, markdown: nil)
        }
        let course = number / notesPerCourse
        let links = (1...linksPerNote).map { offset in "[[Lesson \((number + offset * 7 + edition) % noteCount)]]" }.joined(separator: ", ")
        // One picture a note: every sixth file from the notes on, which is never one of the PDFs.
        let picture = noteCount + number * 6
        let text = "---\ntitle: Lesson \(number)\ntags: [course]\n---\n# Lesson \(number)\n\n![[Figure \(picture).png]]\n\nSee \(links).\n"
        return IndexedFile(path: try VaultPath("Course \(course)/Lesson \(number).md"), size: text.utf8.count, modified: modified, markdown: text)
    }

    // MARK: Times

    private static func timeOneLookup(in index: VaultIndex, sample: Int) throws -> Double {
        let provider = index.baseRecordProvider
        let source = try VaultPath(embeddingNote)
        let lookupCount = BaseIndexRecordProvider.lookupsBeforeLoadingLinks
        let clock = ContinuousClock(), start = clock.now
        for lookup in 0..<lookupCount { _ = provider.resolveLinkTarget("Lesson \(sample * 100 + lookup)", from: source, isWiki: true) }
        try provider.throwIfLookupFailed()
        return GraphiteBenchmarks.milliseconds(start.duration(to: clock.now)) / Double(lookupCount)
    }

    private static func timeGallery(_ definition: BaseDefinition, in index: VaultIndex) async throws -> Double {
        let clock = ContinuousClock(), start = clock.now
        let contents = BaseRecordContents(baseSourceText: baseText, viewTypes: definition.views.map(\.type))
        let provider = index.baseRecordProvider(contents: contents)
        let environment = BaseEvaluationEnvironment(now: startDate, calendar: BaseDateFormatting.displayCalendar, declaredTypes: [:])
        let thisRecord = try await index.baseRecord(at: try VaultPath(embeddingNote))
        let filters = [definition.filters, definition.views[0].filters].compactMap { filter in filter }
        let prefilter = BaseRecordPrefilter.extract(from: filters, definition: definition, environment: environment, thisRecord: thisRecord, provider: provider)
        let engine = BaseQueryEngine(definition: definition, environment: environment, thisRecord: thisRecord, provider: provider)
        let (batch, _) = try await index.baseRecords(matching: prefilter, contents: contents, reusing: LoadedBaseRecords(),
                                                     conditions: BaseFilterConditions(filters: filters, engine: engine))
        _ = try await index.basePropertyKeys(of: batch, limit: 300)
        let (result, _) = engine.runNamingFilesLeftOut(viewIndex: 0, records: batch.records)
        try provider.throwIfLookupFailed()
        let elapsed = GraphiteBenchmarks.milliseconds(start.duration(to: clock.now))
        let coverCount = result.rows.count { row in row.presentation.coverImage != nil }
        guard result.displayedCount == notesPerCourse, coverCount == notesPerCourse, result.problems.isEmpty else {
            throw UnexpectedResult(cardCount: result.displayedCount, coverCount: coverCount, problems: result.problems)
        }
        return elapsed
    }

    private static func printTimes(_ name: String, _ samples: [Double]) {
        let sorted = samples.sorted()
        print(String(format: "%@: %.2f ms (median of %d; fastest %.2f, slowest %.2f)", name, GraphiteBenchmarks.percentile(50, ofAscending: sorted),
                     samples.count, sorted.first ?? 0, sorted.last ?? 0))
    }
}
