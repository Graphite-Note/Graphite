/**
 * File: BasePrefilterPushdownTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The filters a base pushes into the index's SQL give the results a full evaluation gives, every
 *              matching file is loaded however many there are, and bases over a 32,000-file index stay fast.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
import GRDB
@testable import GraphiteIndex
import GraphiteTestSupport

/// A base run as the app runs it: the pre-filter in SQL, compact records of every candidate,
/// then the evaluator. Generated notes only, in a temporary folder.
private struct BaseRun {
    let definition: BaseDefinition
    let rows: [String]
    let matchingCount: Int
    let candidateCount: Int

    static func run(_ baseSource: String, index: VaultIndex) async throws -> BaseRun {
        let definition = try BaseDefinition.parse(baseSource)
        let environment = BaseEvaluationEnvironment()
        let provider = index.baseRecordProvider
        let filters = [definition.filters].compactMap { filter in filter } + definition.views.compactMap(\.filters)
        let prefilter = BaseRecordPrefilter.extract(from: filters, definition: definition, environment: environment, thisRecord: nil, provider: provider)
        let contents = BaseRecordContents(baseSourceText: baseSource, viewTypes: definition.views.map(\.type))
        let batch = try await index.baseRecords(matching: prefilter, contents: contents)
        let result = await Task.detached {
            BaseQueryEngine(definition: definition, environment: environment, thisRecord: nil, provider: provider).run(viewIndex: 0, records: batch.records)
        }.value
        return BaseRun(definition: definition, rows: result.rows.map(\.path.rawValue).sorted(), matchingCount: result.matchingCount, candidateCount: batch.records.count)
    }

    /// The same base evaluated over every file's whole record, without the pre-filter.
    static func fullEvaluation(_ baseSource: String, index: VaultIndex) async throws -> [String] {
        let definition = try BaseDefinition.parse(baseSource)
        let provider = index.baseRecordProvider
        let batch = try await index.baseRecords(matching: BaseRecordPrefilter())
        return await Task.detached {
            BaseQueryEngine(definition: definition, environment: BaseEvaluationEnvironment(), thisRecord: nil, provider: provider)
                .run(viewIndex: 0, records: batch.records).rows.map(\.path.rawValue).sorted()
        }.value
    }
}

final class BasePrefilterPushdownTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!
    private var fileCount = 0

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "PushdownVault", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        // Folders and tags that differ only by case, by a prefix, or by an accent, so a
        // pushed-down filter that reads them more loosely or more strictly than the evaluator shows.
        let folders = ["Recipes", "Recipes/Desserts", "recipes", "Recipes Old", "Archive/Recipes", "Journal", "Café", ""]
        let tagSets = [["recipe"], ["recipe/dessert"], ["Recipe"], ["recipes"], ["travel"], ["café"], [], ["recipe", "travel"]]
        let statuses = ["reading", "done", "Reading", ""]
        var files: [IndexedFile] = []
        for noteNumber in 0..<1_200 {
            let folder = folders[noteNumber % folders.count]
            let tags = tagSets[(noteNumber / 3) % tagSets.count]
            let status = statuses[(noteNumber / 7) % statuses.count]
            let fileExtension = noteNumber % 50 == 0 ? "canvas" : "md"
            let name = String(format: "Note %05d.\(fileExtension)", noteNumber)
            var markdown = "---\n"
            if !status.isEmpty { markdown += "status: \(status)\n" }
            // A name with a letter outside ASCII, which every filter by property lets through.
            if noteNumber % 40 == 0 { markdown += "État: \(noteNumber % 80 == 0 ? "reading" : "neuf")\n" }
            if noteNumber % 5 == 0 { markdown += "Rating: \(noteNumber % 10)\n" }
            markdown += "---\n" + tags.map { tag in "#\(tag)" }.joined(separator: " ") + "\n"
            files.append(IndexedFile(path: try VaultPath(folder.isEmpty ? name : folder + "/" + name), size: 1,
                                     // One a day into the past; every third note was created five years before it changed.
                                     modified: Date.now.addingTimeInterval(-Double(noteNumber) * 86_400),
                                     created: noteNumber % 3 == 0 ? Date.now.addingTimeInterval(-Double(noteNumber + 1_800) * 86_400) : nil, markdown: fileExtension == "md" ? markdown : ""))
        }
        fileCount = files.count
        try await index.update(files, generation: "pushdown")
    }

    override func tearDown() async throws {
        index = nil
        try? FileManager.default.removeItem(at: vault.appendingPathExtension("cache"))
    }

    /// Filters by kind and combined, each with whether the index must narrow its files.
    private static let filterCases: [(filters: String, narrows: Bool)] = [
        ("filters: file.hasTag(\"recipe\")", true),
        ("filters: file.hasTag(\"#recipe/dessert\", \"travel\")", true),
        ("filters: file.inFolder(\"Recipes\")", true),
        ("filters: file.inFolder(\"recipes/\")", true),
        ("filters: file.folder == \"Recipes\"", true),
        ("filters: file.folder == \"/\"", true),
        ("filters: file.tags.contains(\"#recipe\")", true),
        ("filters: file.ext == \"canvas\"", true),
        ("filters: file.name == \"Note 00010\"", true),
        ("filters: file.name == \"Note 00010.md\"", true),
        ("filters: file.basename == \"Note 00011\"", true),
        ("filters: file.hasProperty(\"rating\")", true),
        ("filters: file.hasProperty(\"état\")", false),
        ("filters: note[\"état\"] == \"reading\"", false),
        ("filters: status == \"reading\"", true),
        ("filters:\n  or:\n    - file.hasTag(\"recipe\")\n    - file.inFolder(\"Recipes\")", true),
        ("filters:\n  not:\n    - file.inFolder(\"Recipes\")", true),
        ("filters:\n  not:\n    - file.hasTag(\"recipe\")\n    - file.inFolder(\"Journal\")", true),
        ("filters:\n  and:\n    - file.inFolder(\"Recipes\")\n    - not:\n        - file.hasTag(\"recipe/dessert\")", true),
        ("filters:\n  not:\n    - or:\n        - file.hasTag(\"recipe\")\n        - file.inFolder(\"Journal\")", true),
        ("filters: file.hasTag(\"travel\") || file.inFolder(\"Journal\")", true),
        ("filters: '!file.inFolder(\"Archive\")'", true),
        ("filters: 'file.inFolder(\"Recipes\") && !file.hasTag(\"recipe\")'", true),
        ("filters:\n  or:\n    - file.hasTag(\"café\")\n    - file.inFolder(\"Café\")", false),
        ("filters:\n  not:\n    - file.inFolder(\"Café\")", false),
        ("filters: '!(file.hasTag(\"recipe\") && status == \"done\")'", false),
        ("filters:\n  not:\n    - status == \"done\"", false),
        ("filters:\n  or:\n    - file.hasTag(\"recipe\")\n    - status.contains(\"ead\")", true),
        ("filters: file.name.contains(\"note 0001\")", true),
        ("filters: file.name.contains(\"canvas\")", true),
        ("filters: file.name.contains(\"CAFÉ\") || file.folder.contains(\"café\")", false),
        ("filters: file.name.containsAny(\"00012\", \"00013\")", true),
        ("filters: file.name.containsAll(\"note\", \"00012\")", true),
        ("filters: file.basename.startsWith(\"Note 0002\")", true),
        ("filters: file.name.lower().startsWith(\"note 0002\")", true),
        ("filters: file.path.endsWith(\"7.md\")", true),
        ("filters: file.ext.contains(\"canv\")", true),
        ("filters: file.folder.contains(\"recipes/dess\")", true),
        ("filters: file.folder.startsWith(\"/\")", false),
        ("filters: '!file.folder.contains(\"recipes\")'", false),
        ("filters: 'file.inFolder(\"Recipes\") && !file.name.contains(\"0001\")'", true),
        ("filters: file.mtime > now() - \"100 days\"", true),
        ("filters: file.mtime >= today() - \"30 days\"", true),
        ("filters: file.mtime < now() - \"100 days\"", true),
        ("filters: now() - \"100 days\" < file.mtime", true),
        ("filters: file.ctime > now() - \"1000 days\"", true),
        ("filters: file.ctime <= now() - \"1000 days\"", true),
        ("filters: 'file.mtime > now() - \"200 days\" && file.mtime < now() - \"100 days\"'", true),
        ("filters:\n  or:\n    - file.hasTag(\"recipe\")\n    - file.mtime > now() - \"1 day\"", false),
    ]

    func testEachPushedDownFilterGivesTheResultsOfAFullEvaluation() async throws {
        for (filters, narrows) in Self.filterCases {
            let baseSource = filters + "\nviews:\n  - type: table\n    name: Table\n    order: [file.name, status, Rating]\n"
            let pushedDown = try await BaseRun.run(baseSource, index: index)
            XCTAssertTrue(pushedDown.definition.issues.isEmpty, "\(filters): \(pushedDown.definition.issues)")
            let expected = try await BaseRun.fullEvaluation(baseSource, index: index)
            XCTAssertEqual(pushedDown.rows, expected, filters)
            XCTAssertGreaterThan(expected.count, 0, "\(filters) matches some files")
            if narrows {
                XCTAssertLessThan(pushedDown.candidateCount, fileCount, "\(filters) narrows the files loaded")
            }
        }
    }

    /// A filter by property reads the rows of the names it asks for: a question about letters outside ASCII made it
    /// read every property of the vault.
    func testThePropertyNamesOutsideASCIIAreFoundAndAFilterReadsThroughTheNamesIndex() async throws {
        let index = try XCTUnwrap(index)
        try await index.update([IndexedFile(path: try VaultPath("Other names.md"), size: 1, modified: .now,
                                            markdown: "---\nÉtat: neuf\nzone: a\nZone 2: b\nStraße: c\n---\n")], generation: "names")
        let (names, plan) = try await index.databasePool.read { database in
            let requirement = BasePropertyTextRequirement(key: "status", text: "reading")
            let condition = try XCTUnwrap(try VaultIndex.supersetCondition(for: requirement, in: database))
            let plan = try Row.fetchAll(database, sql: "EXPLAIN QUERY PLAN SELECT path FROM files WHERE \(condition.text)", arguments: condition.arguments)
            return (try VaultIndex.propertyNamesOutsideASCII(in: database), plan.map { row -> String in row["detail"] })
        }
        XCTAssertEqual(Set(names), ["État", "Straße"])
        XCTAssertTrue(plan.contains { step in step.contains("COVERING INDEX properties_key_path_node") }, plan.joined(separator: "; "))
        XCTAssertFalse(plan.contains { step in step.hasPrefix("SCAN properties") }, plan.joined(separator: "; "))
    }

    func testThePropertyNamesOfTheFilesABaseLoaded() async throws {
        let everyFile = try await index.baseRecords(matching: BaseRecordPrefilter())
        let everyKey = try await index.basePropertyKeys(of: everyFile, limit: 300)
        XCTAssertEqual(Set(everyKey), ["status", "Rating", "État"])
        let withoutRating = BaseRecordBatch(records: everyFile.records.filter { record in !record.properties.contains { property in property.key == "Rating" } })
        let fewerKeys = try await index.basePropertyKeys(of: withoutRating, limit: 300)
        XCTAssertEqual(fewerKeys, ["status"])
        let oneKey = try await index.basePropertyKeys(of: everyFile, limit: 1)
        XCTAssertEqual(oneKey.count, 1)
        let noKeys = try await index.basePropertyKeys(of: BaseRecordBatch(records: []), limit: 300)
        XCTAssertEqual(noKeys, [])
    }

    func testANotLetsThroughEveryFileItsConditionCannotRuleOut() async throws {
        let definition = try BaseDefinition.parse("filters:\n  not:\n    - file.inFolder(\"Recipes\")\n    - file.hasProperty(\"rating\")\n")
        let prefilter = BaseRecordPrefilter.extract(from: [definition.filters].compactMap { filter in filter }, definition: definition,
                                                    environment: BaseEvaluationEnvironment(), thisRecord: nil)
        XCTAssertEqual(prefilter.condition, .noneOf([.requirement(.inAnyFolder(["Recipes"]), isExact: true), .requirement(.hasAnyProperty(["rating"]), isExact: false)]))
        XCTAssertTrue(prefilter.requirements.isEmpty)
    }

    func testCompactRecordsKeepOnlyWhatTheBaseNames() {
        let tableOfStatus = BaseRecordContents(baseSourceText: "filters: file.inFolder(\"A\")\nviews:\n  - type: table\n    order: [status]\n", viewTypes: [.table])
        XCTAssertTrue(tableOfStatus.keepsProperty(named: "Status"))
        XCTAssertFalse(tableOfStatus.keepsProperty(named: "rating"))
        XCTAssertFalse(tableOfStatus.keepsTags)
        XCTAssertFalse(tableOfStatus.keepsLinks)
        let mapWithoutAnIconProperty = "views:\n  - type: map\n    coordinates: note.place\n"
        XCTAssertTrue(BaseRecordContents(baseSourceText: mapWithoutAnIconProperty, viewTypes: [.map]).keepsProperty(named: "icon"), "Drawn on the map.")
        XCTAssertFalse(BaseRecordContents(baseSourceText: mapWithoutAnIconProperty, viewTypes: [.map]).keepsProperty(named: "rating"))
        // YAML doubles an apostrophe in single quotes and may break a line at a space; an expression escapes a quote.
        for (sourceText, name) in [("filters: '!note[\"author''s\"].isEmpty()'\n", "Author's"), (#"filters: note["a\"b"] == 1"#, #"a"b"#),
                                   ("filters: note[\"due\n  date\"] == 1\n", "due date")] {
            let contents = BaseRecordContents(baseSourceText: sourceText, viewTypes: [.table])
            XCTAssertTrue(contents.keepsProperty(named: name), sourceText)
            XCTAssertFalse(contents.keepsProperty(named: "other \(name)"), sourceText)
        }
        for sourceText in ["formulas:\n  all: note.keys()\n", "order: [file.properties]", "formulas:\n  x: file.properties.keys()\n", "formulas:\n  x: value.properties[note.key]\n",
                           "formulas:\n  x: file.backlinks.map(value.links)\n", "filters: file.backlinks.contains(file.asLink())", "formulas:\n  x: note[formula.key]\n", "filters: file.hasLink(\"A\")",
                           "filters: file.hasProperty(this.key)"] {
            XCTAssertTrue(BaseRecordContents(baseSourceText: sourceText, viewTypes: [.table]).keepsEveryProperty, sourceText)
        }
        XCTAssertTrue(BaseRecordContents(baseSourceText: "views:\n  - type: timeline\n", viewTypes: [.unsupported("timeline")]).keepsEveryProperty)
        XCTAssertTrue(BaseRecordContents(baseSourceText: "filters: file.hasTag(\"a\")", viewTypes: [.table]).keepsTags)
        // A rollup as the app writes it, and names for columns: the properties read are all named.
        let rollup = """
            formulas:
              average: file.backlinks.map(value.asFile()).filter(list(value.properties.person).contains(file)).map(value.properties["Exam score"]).mean()
            properties:
              formula.average:
                displayName: Average
            """
        let contents = BaseRecordContents(baseSourceText: rollup, viewTypes: [.table])
        XCTAssertFalse(contents.keepsEveryProperty)
        XCTAssertFalse(contents.keepsLinks)
        XCTAssertTrue(contents.keepsProperty(named: "person"))
        XCTAssertTrue(contents.keepsProperty(named: "exam score"))
        XCTAssertFalse(contents.keepsProperty(named: "city"))
    }
}

/// Bases over a generated 32,000-file index: complete results beyond the 5,000 files the
/// index once loaded, and the time each base takes on this build.
final class BaseWholeVaultTimingTests: XCTestCase {
    private static let fileCount = 32_000
    private static let filesPerFolder = 100

    private var vault: URL!
    private var index: VaultIndex!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "WholeVaultBases", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        var files: [IndexedFile] = []
        for noteNumber in 0..<Self.fileCount {
            // One file in a hundred is a recipe by tag, and folder 7 of each 320 holds recipes.
            let folderNumber = noteNumber / Self.filesPerFolder
            let folder = folderNumber == 7 ? "Recipes" : "Notes \(folderNumber % 40)/Sub \(folderNumber)"
            let tags = noteNumber % 100 == 3 ? "#recipe/dessert #food" : "#topic\(noteNumber % 30) #area/part\(noteNumber % 7)"
            let markdown = "---\nstatus: \(["reading", "done", "planned"][noteNumber % 3])\nrating: \(noteNumber % 10)\nauthor: Person \(noteNumber % 200)\n"
                + "created: 2026-01-\(String(format: "%02d", noteNumber % 28 + 1))\n---\n\(tags)\nA line with [[Note \(noteNumber + 1)]] and [[Other]].\n"
            files.append(IndexedFile(path: try VaultPath(String(format: "\(folder)/Note %05d.md", noteNumber)), size: markdown.utf8.count, modified: .now, markdown: markdown))
            if files.count == 4_000 {
                try await index.update(files, generation: "scale")
                files.removeAll(keepingCapacity: true)
            }
        }
        if !files.isEmpty { try await index.update(files, generation: "scale") }
    }

    override func tearDown() async throws {
        index = nil
        try? FileManager.default.removeItem(at: vault.appendingPathExtension("cache"))
    }

    private static let view = "\nviews:\n  - type: table\n    name: Table\n    order: [file.name, status, rating]\n    sort:\n      - property: file.name\n        direction: ASC\n"

    /// The fastest of three runs, which leaves out the first statement's preparation, in the test process's processor time:
    /// on a Mac busy with other builds the wall clock also counted the waits for a core (1.6 s for the whole vault, 1.5 alone).
    private func timedRun(_ baseSource: String) async throws -> (run: BaseRun, elapsedSeconds: Double) {
        var fastest = Double.infinity
        var lastRun: BaseRun?
        for _ in 0..<3 {
            let (run, seconds) = try await ProcessorTime.inThisProcess { try await BaseRun.run(baseSource, index: index) }
            lastRun = run
            fastest = min(fastest, seconds)
        }
        return (try XCTUnwrap(lastRun), fastest)
    }

    func testBasesOverAWholeVaultAreCompleteAndFast() async throws {
        let tagged = try await timedRun("filters: file.hasTag(\"recipe\")" + Self.view)
        XCTAssertEqual(tagged.run.matchingCount, Self.fileCount / 100)
        let inFolder = try await timedRun("filters: file.inFolder(\"Recipes\")" + Self.view)
        XCTAssertEqual(inFolder.run.matchingCount, Self.filesPerFolder)
        let either = try await timedRun("filters:\n  or:\n    - file.hasTag(\"recipe\")\n    - file.inFolder(\"Recipes\")" + Self.view)
        XCTAssertEqual(either.run.matchingCount, Self.fileCount / 100 + Self.filesPerFolder - 1, "Note 00703 is in both.")
        let everything = try await timedRun("views:\n  - type: table\n    name: Table\n    order: [file.name, status, rating]\n")
        XCTAssertEqual(everything.run.matchingCount, Self.fileCount, "Every file, far beyond 5,000.")
        let manyMatches = try await timedRun("filters:\n  or:\n    - status == \"reading\"\n    - file.inFolder(\"Recipes\")" + Self.view)
        let readingOrRecipeCount = (0..<Self.fileCount).filter { noteNumber in noteNumber % 3 == 0 || noteNumber / Self.filesPerFolder == 7 }.count
        XCTAssertEqual(manyMatches.run.matchingCount, readingOrRecipeCount, "Every match, beyond 5,000.")
        print(String(format: "Bases over %d files: tag %.1f ms (%d files loaded), folder %.1f ms (%d), tag or folder %.1f ms (%d), every file %.0f ms, status or folder %.0f ms (%d matches)",
                     Self.fileCount, tagged.elapsedSeconds * 1_000, tagged.run.candidateCount, inFolder.elapsedSeconds * 1_000, inFolder.run.candidateCount,
                     either.elapsedSeconds * 1_000, either.run.candidateCount, everything.elapsedSeconds * 1_000, manyMatches.elapsedSeconds * 1_000,
                     manyMatches.run.matchingCount))
        SharedRunner.assertWithinTimingBudget(tagged.elapsedSeconds, isLessThan: 0.1)
        SharedRunner.assertWithinTimingBudget(inFolder.elapsedSeconds, isLessThan: 0.1)
        SharedRunner.assertWithinTimingBudget(either.elapsedSeconds, isLessThan: 0.1)
        SharedRunner.assertWithinTimingBudget(everything.elapsedSeconds, isLessThan: 1.5)
    }
}
