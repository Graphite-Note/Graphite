/**
 * File: VaultTagsAndPropertiesTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The vault's tags and properties, and the link graph built from the index.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import XCTest
import GRDB
@testable import GraphiteIndex
import GraphiteCore
import GraphiteTestSupport

final class VaultTagsAndPropertiesTests: XCTestCase {
    private var directory: URL!
    private var index: VaultIndex!

    override func setUp() async throws {
        directory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        try await index.update([
            IndexedFile(path: try VaultPath("Algebra.md"), size: 1, modified: .now,
                        markdown: "---\nstatus: draft\ndue: 2026-10-01\ntags: [course/math]\n---\n#course/math/linear and #exam"),
            IndexedFile(path: try VaultPath("Physics.md"), size: 1, modified: .now,
                        markdown: "---\nStatus: done\nrating: 4\n---\n#course/physics"),
            IndexedFile(path: try VaultPath("Diary.md"), size: 1, modified: .now,
                        markdown: "---\nstatus:\nmood: calm\n---\n#Course and #exam"),
        ], generation: "test")
    }

    func testNestedTagCountsCountEachNoteOncePerLevel() async throws {
        let counts = try await index.nestedTagCounts()
        let countByTag = Dictionary(uniqueKeysWithValues: counts.map { count in (count.tag.lowercased(), count.fileCount) })
        XCTAssertEqual(countByTag, [
            "course": 3, "course/math": 1, "course/math/linear": 1, "course/physics": 1, "exam": 2,
        ], "Algebra has course/math twice (property and text) and counts once.")
    }

    func testNestedTagsDifferingInANonASCIICapitalAreCountedOverTheUnionOfNotes() async throws {
        let otherDirectory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        let unionIndex = try VaultIndex(databaseURL: otherDirectory.appendingPathComponent("index.sqlite"))
        try await unionIndex.update([
            IndexedFile(path: try VaultPath("A.md"), size: 1, modified: .now, markdown: "#Étude/un"),
            IndexedFile(path: try VaultPath("B.md"), size: 1, modified: .now, markdown: "#Étude/un"),
            IndexedFile(path: try VaultPath("C.md"), size: 1, modified: .now, markdown: "#étude/deux"),
            IndexedFile(path: try VaultPath("D.md"), size: 1, modified: .now, markdown: "#étude #Étude"),
        ], generation: "test")

        let counts = try await unionIndex.nestedTagCounts()

        XCTAssertEqual(counts.filter { count in count.tag.lowercased() == "étude" }.map(\.fileCount), [4], "Four notes carry the tag in one spelling or the other, counted once in one row.")
        let nodes = TagTree.nodes(from: counts.map { count in (count.tag, count.fileCount) }, sortedBy: .nameAscending)
        XCTAssertEqual(nodes.first?.fileCount, 4)
    }

    func testTheLevelsOfATag() {
        XCTAssertEqual(VaultIndex.levels(ofTag: "course/math/linear"), ["course", "course/math", "course/math/linear"])
        XCTAssertEqual(VaultIndex.levels(ofTag: "exam"), ["exam"])
        XCTAssertEqual(VaultIndex.levels(ofTag: "exam/"), ["exam"])
        XCTAssertEqual(VaultIndex.levels(ofTag: "/exam"), ["/exam"])
    }

    /// The list shows the spelling most notes use and takes the values of the first notes by path, whichever was indexed or saved last.
    func testAPropertyIsNamedAsMostNotesWriteItAndTypedAfterItsFirstNotes() async throws {
        let otherDirectory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        let otherIndex = try VaultIndex(databaseURL: otherDirectory.appendingPathComponent("index.sqlite"))
        for number in 0..<8 {
            // The first note by path, the last one indexed, is alone in writing "Mark".
            let markdown = "---\n\(number == 7 ? "Mark" : "mark"): \(number)\n\(number < 2 ? "MARK: again\n" : "")---\n"
            try await otherIndex.update([IndexedFile(path: try VaultPath("Note \(9 - number).md"), size: 1, modified: .now, markdown: markdown)], generation: "test")
        }

        let usages = try await otherIndex.propertyUsages(sampleCount: 3)

        XCTAssertEqual(usages.map(\.key), ["mark"])
        XCTAssertEqual(usages.map(\.fileCount), [8], "A note with the name in two spellings counts once.")
        XCTAssertEqual(usages.first?.sampleValues, [7, 6, 5].map { number in .scalar(text: "\(number)", isPlain: true) })
    }

    func testOfTwoSpellingsInAsManyNotesTheFirstNotesIsShown() async throws {
        let otherDirectory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        let otherIndex = try VaultIndex(databaseURL: otherDirectory.appendingPathComponent("index.sqlite"))
        try await otherIndex.update([("B.md", "Status"), ("A.md", "status"), ("C.md", "Étude"), ("D.md", "étude")].map { path, key in
            IndexedFile(path: try VaultPath(path), size: 1, modified: .now, markdown: "---\n\(key): x\n---\n")
        }, generation: "test")
        let usages = try await otherIndex.propertyUsages()
        XCTAssertEqual(Set(usages.map(\.key)), ["status", "Étude"])
    }

    func testPropertyUsagesIgnoreCapitalsAndKeepSampleValues() async throws {
        let usages = try await index.propertyUsages()
        let usageByKey = Dictionary(uniqueKeysWithValues: usages.map { usage in (usage.key.lowercased(), usage) })
        XCTAssertEqual(Set(usageByKey.keys), ["status", "due", "tags", "rating", "mood"])
        XCTAssertEqual(usageByKey["status"]?.fileCount, 3, "status and Status are one property.")
        XCTAssertEqual(usageByKey["status"]?.sampleValues.count, 3)
        XCTAssertEqual(NoteProperties.type(ofKey: "due", sampleValues: usageByKey["due"]?.sampleValues ?? [], declaredTypes: [:]), .date)
        XCTAssertEqual(NoteProperties.type(ofKey: "rating", sampleValues: usageByKey["rating"]?.sampleValues ?? [], declaredTypes: [:]), .number)

        let statusPaths = try await index.paths(withPropertyKey: "STATUS").map(\.rawValue)
        XCTAssertEqual(statusPaths, ["Algebra.md", "Diary.md", "Physics.md"])
        let moodPaths = try await index.paths(withPropertyKey: "mood").map(\.rawValue)
        XCTAssertEqual(moodPaths, ["Diary.md"])
    }

    /// HUNT-887: `Étude` and `étude` were two properties, and a rename of one left the other's notes as they were.
    func testAPropertyWhoseSpellingsDifferInANonASCIICapitalIsOne() async throws {
        let otherDirectory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        let accentedIndex = try VaultIndex(databaseURL: otherDirectory.appendingPathComponent("index.sqlite"))
        try await accentedIndex.update([
            IndexedFile(path: try VaultPath("A.md"), size: 1, modified: .now, markdown: "---\nétude: un\n---\n"),
            IndexedFile(path: try VaultPath("B.md"), size: 1, modified: .now, markdown: "---\nétude: deux\n---\n"),
            IndexedFile(path: try VaultPath("C.md"), size: 1, modified: .now, markdown: "---\nÉtude: un\n---\n"),
            IndexedFile(path: try VaultPath("D.md"), size: 1, modified: .now, markdown: "---\nautre: un\n---\n"),
            IndexedFile(path: try VaultPath("E.md"), size: 1, modified: .now, markdown: "---\ne\u{301}tude: un\n---\n"),
            IndexedFile(path: try VaultPath("F.md"), size: 1, modified: .now, markdown: "---\netude: un\n---\n"),
        ], generation: "test")

        let usages = try await accentedIndex.propertyUsages()
        XCTAssertEqual(usages.map(\.key).sorted(), ["autre", "etude", "étude"], "One row, written as most notes write it; without its accent it is another.")
        let usage = try XCTUnwrap(usages.first { usage in usage.key == "étude" })
        XCTAssertEqual(usage.fileCount, 4)
        XCTAssertEqual(usage.sampleValues.count, 4)

        for spelling in ["étude", "Étude"] {
            let paths = try await accentedIndex.paths(withPropertyKey: spelling).map(\.rawValue)
            XCTAssertEqual(paths, ["A.md", "B.md", "C.md", "E.md"], "Also where the accent is a character of its own.")
            let values = try await accentedIndex.propertyValues(of: spelling, matching: "")
            XCTAssertEqual(values.map(\.value), ["un", "deux"])
            XCTAssertEqual(values.map(\.fileCount), [3, 1])
        }
    }
}

final class VaultGraphTests: XCTestCase {
    func testGraphResolvesLinksAsEverywhereElse() async throws {
        let directory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        func file(_ path: String, _ markdown: String?) throws -> IndexedFile {
            IndexedFile(path: try VaultPath(path), size: 1, modified: .now, markdown: markdown)
        }
        try await index.update([
            try file("Course/Lecture.md", "---\nrelated: \"[[Sampling]]\"\n---\n[[Sampling#Aliasing]] ![[figure.png]] [md](../Summary.md) [[Missing]] [[Twin]] [site](https://example.com) #course"),
            try file("Course/Sampling.md", "Back to [[Lecture]]."),
            try file("Summary.md", "Nothing links out."),
            try file("Course/figure.png", nil),
            try file("A/Twin.md", ""), try file("B/Twin.md", ""),
        ], generation: "test")
        let graph = try await index.linkGraph()
        XCTAssertEqual(Set(graph.edges), [
            GraphEdge(source: "Course/Lecture.md", target: "Course/Sampling.md"),
            GraphEdge(source: "Course/Lecture.md", target: "Course/figure.png"),
            GraphEdge(source: "Course/Lecture.md", target: "Summary.md"),
            GraphEdge(source: "Course/Lecture.md", target: "Missing"),
            GraphEdge(source: "Course/Lecture.md", target: "#course"),
            GraphEdge(source: "Course/Sampling.md", target: "Course/Lecture.md"),
            GraphEdge(source: "Course/Lecture.md", target: "A/Twin.md"),
        ], "The property link and the text link are one edge; Twin means one of its files, as in Obsidian; the web link is left out.")
        XCTAssertEqual(graph.nodes.first { node in node.id == "Course/figure.png" }?.kind, .attachment)
        XCTAssertEqual(graph.nodes.first { node in node.id == "Missing" }?.kind, .unresolved)
        XCTAssertEqual(graph.nodes.filter { node in node.kind == .note }.count, 5)
    }
}

final class GraphLinkResolverTests: XCTestCase {
    /// The graph resolves links in memory; it must agree with the index everywhere.
    func testResolvesExactlyAsTheIndexDoes() async throws {
        let directory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        let names = ["Course/Lecture.md", "Course/lecture notes.md", "Archive/Lecture.md", "Homework 2.1.md", "Books/Étude.md", "covers/Book cover.png",
                     "Other/covers/Book cover.png", "Deep/Nested/Plan.MD", "Twin/One.md", "Twin/one.md", "Alias target.md", "Summary.md", "ÄPFEL.md"]
        var files: [IndexedFile] = []
        for name in names {
            let markdown: String? = name.hasSuffix("Alias target.md") ? "---\naliases: [Nickname, SHOUT]\n---\n" : (name.hasSuffix(".png") ? nil : "")
            files.append(IndexedFile(path: try VaultPath(name), size: 1, modified: .now, markdown: markdown))
        }
        try await index.update(files, generation: "test")
        let resolver = try await index.graphLinkResolver()
        let sources = [try VaultPath("Course/Index.md"), try VaultPath("Top.md"), try VaultPath("Deep/Nested/Here.md")]
        let targets = ["Lecture", "lecture", "LECTURE", "Lecture.md", "Course/Lecture", "Archive/Lecture", "lecture notes", "Homework 2.1", "Étude", "e\u{301}tude",
                       "covers/Book cover.png", "COVERS/book cover.png", "Book cover.png", "Plan", "plan.md", "Plan.MD", "One", "one", "Nickname", "nickname",
                       "shout", "Summary#Heading", "#Heading", "Missing", "äpfel", "ÄPFEL", "../Summary.md", "Nested/Plan.MD", "",
                       "Nested/Plan", "ested/Plan", "%/Plan", "covers/Book_cover.png", "Other/covers/Book cover.png", "/covers/Book cover.png", "covers/", "/"]
        for source in sources {
            for target in targets {
                for isWiki in [true, false] {
                    let expected = try await index.resolve(target, from: source, isWiki: isWiki).map(\.rawValue)
                    XCTAssertEqual(resolver.resolve(target, from: source, isWiki: isWiki), expected, "\(target) from \(source.rawValue), isWiki \(isWiki)")
                }
            }
        }
    }

    /// A link by partial path read the path of every file in the vault: 20 to 60 ms each in a vault of 32,000 notes.
    func testAPartialPathIsFoundThroughTheIndexOfFileNames() async throws {
        let directory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        let plan = try await index.databasePool.read { database in
            try Row.fetchAll(database, sql: "EXPLAIN QUERY PLAN " + VaultIndex.pathsByEndingQuery, arguments: ["", "", ""]).map { row -> String in row["detail"] }
        }
        XCTAssertTrue(plan.contains { step in step.contains("files_folded_name") }, plan.joined(separator: "; "))
        XCTAssertFalse(plan.contains { step in step.hasPrefix("SCAN") }, plan.joined(separator: "; "))
    }
}
