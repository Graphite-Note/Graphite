/**
 * File: FolderRenamePlanningTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Planning a folder's rename reads the notes linking into it together and resolves only the links that
 *              may reach a moved file, and still rewrites every kind of link to the folder's files, also when the
 *              notes are read and their links resolved in several groups.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 14/12/2026
 */

import XCTest
@testable import GraphiteIndex
@testable import GraphiteCore
import GraphiteTestSupport

/// Seen 2026-12-14 in a Debug copy of the Mac app with a vault of 32,101 notes: renaming a folder of 3,210 notes left its
/// old name in the tree for about 3 minutes, as the notes linking into it were looked up one moved file at a time and
/// every link of each was resolved.
final class FolderRenamePlanningTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!
    private var operations: VaultFileOperations!

    /// The folder's files, and notes outside it linking in each way a resolver reads a link.
    private let files: [String: String] = [
        "Course/Week 1.md": "---\naliases: [First week]\n---\n# Week 1\n",
        "Course/Week 2.md": "# Week 2\n",
        "Course/diagram.png": "png",
        "Course/Sub/Deep.md": "# Deep\n",
        "By name.md": "See [[Week 1]] and [[Week 2#Summary|the summary]].\n",
        "By picture.md": "![[diagram.png]]\n",
        "By path end.md": "[[Sub/Deep]]\n",
        "By root path.md": "[[/Course/Week 1]]\n",
        "By alias.md": "[[First week]]\n",
        "By property.md": "---\nrelated: \"[[Week 2]]\"\n---\nText.\n",
        "Folder/By relative path.md": "[week](../Course/Week%201.md)\n",
        "Unrelated.md": "[[Elsewhere]] and [notes](Folder/By%20relative%20path.md) and [[By name]].\n",
        "Elsewhere.md": "# Elsewhere\n",
    ]

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "FolderRenamePlanning", for: self).root
        for (path, text) in files {
            let location = vault.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: location)
        }
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        operations = VaultFileOperations(store: VaultStore(root: vault), index: index)
    }

    private var folderFiles: Set<VaultPath> {
        get throws { Set(try ["Course/Week 1.md", "Course/Week 2.md", "Course/diagram.png", "Course/Sub/Deep.md"].map { path in try VaultPath(path) }) }
    }

    /// The notes are read in groups of `notesReadTogether` and each group's links resolved in one index read, once per
    /// folder: every note of every group is rewritten as it would be alone, whatever its folder.
    func testNotesPlannedInSeveralGroupsAreEachRewrittenAsAlone() async throws {
        let noteCount = VaultFileOperations.notesReadTogether * 2 + 31
        var expectedTexts: [String: String] = [:]
        for number in 0..<noteCount {
            let folder = ["Folder", "Other", "Deeper/Still"][number % 3]
            let upward = folder == "Deeper/Still" ? "../../" : "../"
            let path = "\(folder)/Linker \(number).md"
            let location = vault.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("[[/Course/Week 1]] [w](\(upward)Course/Week%201.md) [[Week 2]] [[Elsewhere]]\n".utf8).write(to: location)
            expectedTexts[path] = "[[/Lectures/Week 1]] [w](\(upward)Lectures/Week%201.md) [[Week 2]] [[Elsewhere]]\n"
        }
        _ = try await index.reconcile(root: vault)

        let plan = try await operations.linkUpdates(forMoving: try VaultPath("Course"), to: try VaultPath("Lectures"))

        XCTAssertEqual(plan.notesNotUpdated, [:])
        let updatedTexts = Dictionary(uniqueKeysWithValues: plan.updates.map { update in (update.path.rawValue, update.updatedText) })
        for (path, expectedText) in expectedTexts { XCTAssertEqual(updatedTexts[path], expectedText, path) }
        XCTAssertEqual(updatedTexts["By root path.md"], "[[/Lectures/Week 1]]\n", "The notes from before are rewritten too.")
    }

    func testTheNotesLinkingToAFoldersFilesReadTogetherAreThoseEachFileFindsAlone() async throws {
        var foundOneByOne = Set<VaultPath>()
        for file in try folderFiles { foundOneByOne.formUnion(try await index.linkingNotes(to: file)) }
        let foundTogether = try await index.linkingNotes(toAnyOf: try folderFiles)
        XCTAssertEqual(foundTogether, foundOneByOne)
        XCTAssertEqual(Set(foundTogether.map(\.rawValue)),
                       ["By name.md", "By picture.md", "By path end.md", "By root path.md", "By alias.md", "By property.md",
                        "Folder/By relative path.md"])
    }

    func testOnlyLinksNamingNoMovedFileOrAliasAreLeftUnresolved() throws {
        let names = MovedFileNames(moving: try folderFiles, foldedAliases: ["first week"])
        let source = try VaultPath("Folder/Note.md")
        func mayReach(_ text: String) throws -> Bool {
            let link = try XCTUnwrap(try NoteLinkScanner.links(in: text).first, text)
            return names.mayReach(link, from: source)
        }
        for text in ["[[Week 1]]", "[[week 1.md]]", "[[Week 2#Summary|the summary]]", "![[diagram.png]]", "[[Sub/Deep]]",
                     "[[/Course/Week 1]]", "[[First Week]]", "[week](../Course/Week%201.md)", "[w](<Week 2.md>)"] {
            XCTAssertTrue(try mayReach(text), "\(text) may reach a moved file.")
        }
        for text in ["[[Elsewhere]]", "[[Week 3]]", "[notes](Folder/By%20relative%20path.md)", "![[diagram.jpg]]", "[f](First%20week.md)"] {
            XCTAssertFalse(try mayReach(text), "\(text) names no moved file.")
        }
    }

    func testRenamingTheFolderRewritesEveryKindOfLinkToItsFiles() async throws {
        let plan = try await operations.linkUpdates(forMoving: try VaultPath("Course"), to: try VaultPath("Lectures"))
        let updatedTexts = Dictionary(uniqueKeysWithValues: plan.updates.map { update in (update.path.rawValue, update.updatedText) })
        XCTAssertEqual(updatedTexts["By root path.md"], "[[/Lectures/Week 1]]\n")
        XCTAssertEqual(updatedTexts["Folder/By relative path.md"], "[week](../Lectures/Week%201.md)\n")
        XCTAssertEqual(updatedTexts["By path end.md"], "[[Lectures/Sub/Deep]]\n")
        XCTAssertNil(updatedTexts["Unrelated.md"], "Its links reach files that stay.")
        XCTAssertNil(updatedTexts["By name.md"], "A link by a unique name still reaches the file in its new folder.")
        XCTAssertTrue(plan.notesNotUpdated.isEmpty, "\(plan.notesNotUpdated)")
    }
}
