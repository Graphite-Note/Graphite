/**
 * File: QuickSwitcherNamesTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The quick switcher's names come from the index on names without losing one that matches.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteIndex
import GraphiteCore
import GraphiteTestSupport

/// Which files the quick switcher reads (`QuickSwitcherNames`), against matching every name of the vault.
final class QuickSwitcherNamesTests: XCTestCase {
    private var index: VaultIndex!

    override func setUp() async throws {
        let directory = try TemporaryVault.make(prefix: "TemporaryFolder", for: self).root
        index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
    }

    private func file(_ path: String) throws -> IndexedFile {
        IndexedFile(path: try VaultPath(path), size: 1, modified: Date(timeIntervalSince1970: 100), markdown: path.hasSuffix(".md") ? "text" : nil)
    }

    func testEveryNameTheMatcherAcceptsIsFoundWithItsScore() async throws {
        let paths = [
            "Élan vital.md", "elan.md", "Notes/Über.md", "Notes/ueber.md", "Straße.md", "strasse.md", "ﬁle.md", "Deep/er/Lecture 1.md", "lecture.png", "100%.md",
            "a_b.md", ".md", "Folder.with.dots.md", "UPPER.MD", "Guide.markdown", "Board.canvas", "Table.base",
        ]
        try await index.update(try paths.map(file), generation: "test")
        for query in ["elan", "Élan", "ÉLAN", "uber", "ss", "fi", "lec", "l 1", "100%", "a_b", "md", "up", "gui", "e", "canvas", "zzz", "lecture"] {
            let matches = try await index.quickSwitcherMatches(for: query)
            let expected = try paths.compactMap { path -> String? in
                FuzzyMatcher.match(query, in: VaultIndex.switcherName(try VaultPath(path))).map { match in "\(path) \(match.score) \(match.matchedRanges)" }
            }
            XCTAssertEqual(Set(matches.map { match in "\(match.path.rawValue) \(match.score) \(match.matchedRanges)" }), Set(expected), query)
        }
    }

    /// One letter starts more names than are ranked: the exact name and the shortest are among those that are.
    func testTheExactAndTheShortestNamesAreRankedWhenALetterStartsTooManyNames() async throws {
        var files = try (0..<(VaultIndex.maximumQuickSwitcherCandidates + 200)).map { number in try file("A/Lecture number \(10_000 + number).md") }
        files.append(try file("Some/Very/Deep/Folder/L.md"))
        files.append(try file("Some/Very/Deep/Folder/La.md"))
        files.append(try file("Some/Very/Deep/Folder/L.png"))
        for start in stride(from: 0, to: files.count, by: 1_000) {
            try await index.update(Array(files[start..<min(start + 1_000, files.count)]), generation: "bulk")
        }

        let matches = try await index.quickSwitcherMatches(for: "l")
        let pictures = try await index.quickSwitcherMatches(for: "l", onlyFileExtensions: ["png"])

        XCTAssertEqual(matches.prefix(2).map(\.path.rawValue), ["Some/Very/Deep/Folder/L.md", "Some/Very/Deep/Folder/La.md"])
        XCTAssertEqual(pictures.map(\.path.rawValue), ["Some/Very/Deep/Folder/L.png"])
    }

    /// More pictures than are ranked hold the query, all with names shorter than the notes' or starting with it, which the notes do not.
    func testNotesAreNotLeftOutForThousandsOfPicturesThatMatchToo() async throws {
        var files = try (0..<(VaultIndex.maximumQuickSwitcherCandidates + 200)).flatMap { number in
            [try file("Attachments/Pasted image \(10_000 + number).png"), try file("Photos/IMG_\(10_000 + number).jpg")]
        }
        files += [try file("Physics/Introduction to medical image processing.md"), try file("Physics/Impulse response of linear systems.md"),
                  try file("Physics/Paper on the theory of operators.md")]
        for start in stride(from: 0, to: files.count, by: 1_000) {
            try await index.update(Array(files[start..<min(start + 1_000, files.count)]), generation: "bulk")
        }
        for (query, note) in [("image", "Introduction to medical image processing.md"), ("im", "Impulse response of linear systems.md"),
                              ("pa", "Paper on the theory of operators.md")] {
            let matches = try await index.quickSwitcherMatches(for: query)
            let pictures = try await index.quickSwitcherMatches(for: query, onlyFileExtensions: ["png", "jpg"])
            XCTAssertEqual(matches.first?.path.name, note, query)
            XCTAssertEqual(pictures.count, 60, query)
        }
    }

    /// Several words that no name holds are looked for in the paths, whatever their accents and capitals.
    func testWordsAreFoundInFoldersEachInOnePiece() async throws {
        let paths = [
            "Physics/Lecture 1.md", "Physics/Lecture 1.pdf", "PHYSIK/Übungen/Blatt 3.md", "École/Été.md", "Straße/Haus 5.md", "100%/a_b.md",
            "Cooking/Pasta.md", "pahay/slow case t ure.md",
        ]
        try await index.update(try paths.map(file), generation: "test")
        let expectations: [(query: String, paths: [String])] = [
            ("physics lecture", ["Physics/Lecture 1.md", "Physics/Lecture 1.pdf"]), ("PHYSICS 1", ["Physics/Lecture 1.md", "Physics/Lecture 1.pdf"]),
            ("physik blatt", ["PHYSIK/Übungen/Blatt 3.md"]), ("ubungen 3", ["PHYSIK/Übungen/Blatt 3.md"]), ("ecole ete", ["École/Été.md"]),
            ("strasse haus", ["Straße/Haus 5.md"]), ("100% a_b", ["100%/a_b.md"]), ("lecture physics", []), ("cooking blatt", []),
        ]
        for (query, expectedPaths) in expectations {
            let matches = try await index.quickSwitcherMatches(for: query)
            XCTAssertEqual(matches.map(\.path.rawValue), expectedPaths, query)
        }
        let documents = try await index.quickSwitcherMatches(for: "physics lecture", onlyFileExtensions: ["pdf"])
        XCTAssertEqual(documents.map(\.path.rawValue), ["Physics/Lecture 1.pdf"])
    }

    /// A `/` asks for the path itself: the path equal to the query first, then those holding it in a row.
    func testAQueryWithASlashIsLookedForInThePaths() async throws {
        let paths = ["Übungen/Blatt 3 alt.md", "Archiv/Übungen/Blatt 3.md", "Übungen/Blatt 3.md", "Übungen/Blatt 3.pdf", "Blatt 3.md"]
        try await index.update(try paths.map(file), generation: "test")
        let matches = try await index.quickSwitcherMatches(for: "übungen/blatt 3")
        let documents = try await index.quickSwitcherMatches(for: "ÜBUNGEN/b", onlyFileExtensions: ["pdf"])
        XCTAssertEqual(matches.first?.path.rawValue, "Übungen/Blatt 3.md")
        XCTAssertEqual(Set(matches.map(\.path.rawValue)), Set(paths.dropLast()))
        XCTAssertEqual(documents.map(\.path.rawValue), ["Übungen/Blatt 3.pdf"])
    }

    func testANameLosesItsMarkdownExtensionAsFoundationTakesItOff() {
        for name in ["Lecture.md", ".md", "a.md", "x..md", "UPPER.MD", "Guide.markdown", "photo.png", "no extension", "Folder/.md", "Folder/é.md", "md", ""] {
            let isMarkdown = DocumentKind(fileExtension: (name as NSString).pathExtension) == .markdown
            XCTAssertEqual(VaultIndex.switcherPathText(name), isMarkdown ? (name as NSString).deletingPathExtension : name, name)
        }
    }
}
