/**
 * File: GraphLinkPlainNamesTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Checks that the graph's shortcut for links that write a plain name finds what trying every candidate finds,
 *              and that the graph is the same whichever note was saved last.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteIndex
import GraphiteCore
import GraphiteTestSupport

final class GraphLinkPlainNamesTests: XCTestCase {
    private func makeIndex() throws -> VaultIndex {
        let directory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        return try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
    }

    func testThePlainNamesOfLinksMeanWhatEveryCandidateMeans() async throws {
        let index = try makeIndex()
        var generator = SeededRandomNumberGenerator(seed: 5)
        let folders = ["", "Course/", "course 2/", "Course/Part 1/", "Part 1/", "Archive/Part 1/"]
        let names = ["Note", "note", "Exam", "Exam 2", "Étude", "Paper", "Lab (1)", "Report.v2", "Part 1", "Plan", "Plan B"]
        var files: [IndexedFile] = []
        for folder in folders {
            for name in names where Int.random(in: 0..<3, using: &generator) == 0 {
                let fileExtension = [".md", ".md", ".md", ".png", ""].randomElement(using: &generator) ?? ""
                let alias = ["Exam", "Summary", "summary", "Course/Note", "Étude"].randomElement(using: &generator) ?? ""
                files.append(IndexedFile(path: try VaultPath(folder + name + fileExtension), size: 1, modified: .now,
                                         markdown: fileExtension == ".md" ? "---\naliases: [\(alias)]\n---\n" : nil))
            }
        }
        try await index.update(files, generation: "test")
        let resolver = try await index.graphLinkResolver()

        let endings = ["", "", "", "", ".md", "#Heading", " ", "/", ".png", "%20"]
        let beginnings = [""] + folders + ["/", "./", "../", "//", " ", "PART 1/", "Part 1//"]
        var plainNameCount = 0
        for source in try files.map(\.path) + [VaultPath("Elsewhere/Deep/Source.md")] {
            for name in names + ["Summary", "NOTE", "Missing", "exam"] {
                for beginning in beginnings {
                    let target = beginning + name + (endings.randomElement(using: &generator) ?? "")
                    for isWiki in [true, false] {
                        guard let plainAnswer = resolver.resolvePlainName(target, from: source, isWiki: isWiki) else { continue }
                        plainNameCount += 1
                        XCTAssertEqual(plainAnswer, resolver.resolveByCandidates(target, from: source, isWiki: isWiki), "\(target) from \(source), \(isWiki)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(plainNameCount, 500, "The shortcut answers most links that write a name.")
    }

    func testTheGraphIsTheSameWhicheverNoteWasSavedLast() async throws {
        func file(_ number: Int) throws -> IndexedFile {
            IndexedFile(path: try VaultPath("Folder \(number % 3)/Note \(number).md"), size: 1, modified: .now, markdown: """
                ---
                about: "[[Note \(number / 2)]]"
                ---
                [[Note \((number + 5) % 40)]] [[Missing \(number % 7)]] [[missing \(number % 4)]] [[Note \((number + 1) % 40)]] [[Note \((number + 5) % 40)|again]] #tag\(number % 3)
                """)
        }
        let inOrder = try makeIndex(), backwards = try makeIndex()
        for number in 0..<40 { try await inOrder.update([try file(number)], generation: "test") }
        for number in (0..<40).reversed() { try await backwards.update([try file(number)], generation: "test") }

        let graph = try await inOrder.linkGraph(), otherGraph = try await backwards.linkGraph()

        XCTAssertEqual(graph.nodes.filter { node in node.kind != .tag }, otherGraph.nodes.filter { node in node.kind != .tag })
        let tags = Set(graph.nodes.filter { node in node.kind == .tag }.map(\.id))
        XCTAssertEqual(graph.edges.filter { edge in !tags.contains(edge.target) }, otherGraph.edges.filter { edge in !tags.contains(edge.target) })
        XCTAssertEqual(Set(graph.edges), Set(otherGraph.edges))
        XCTAssertEqual(graph.counts, LinkGraph.Counts(notes: 40, tags: 3, unresolved: 7, links: graph.counts.links))
    }
}
