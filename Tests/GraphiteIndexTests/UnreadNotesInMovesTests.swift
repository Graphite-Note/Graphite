/**
 * File: UnreadNotesInMovesTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Notes the index never read cannot be found by their links, so a move looks at their bytes
 *              when they are on this device and says how many it could not look at when they are not. Notes in the
 *              cloud cost one system call each, and those a move must read are asked for all at once.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 14/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport
import Synchronization

final class UnreadNotesInMovesTests: XCTestCase {
    private func oversizedNote(linkingTo target: String) -> Data {
        Data(("[[" + target + "]]\n" + String(repeating: "x", count: 8 * 1_048_576 + 1)).utf8)
    }

    private func makeVault(_ files: [String: Data]) async throws -> (VaultIndex, URL) {
        let root = try TemporaryVault.make(prefix: "UnreadVault", for: self).root.resolvingSymlinksInPath()
        for (relativePath, contents) in files { try contents.write(to: root.appendingPathComponent(relativePath)) }
        let indexFolder = try TemporaryVault.make(prefix: "UnreadIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: root)
        return (index, root)
    }

    /// HUNT-079. Notes in the cloud have no link rows; before, nothing was said about them.
    func testNotesInTheCloudAreCountedAsNotChecked() async throws {
        let (index, root) = try await makeVault(["Target.md": Data(), "Linker.md": Data("[[Target]]".utf8), "Cloud.md": oversizedNote(linkingTo: "Target")])
        let cloudLocation = root.appendingPathComponent("Cloud.md").standardizedFileURL.path
        let operations = VaultFileOperations(store: VaultStore(root: root), index: index) { location in location.standardizedFileURL.path == cloudLocation }

        let plan = try await operations.linkUpdates(forMoving: try VaultPath("Target.md"), to: try VaultPath("Renamed.md"))

        XCTAssertEqual(plan.notesNotChecked.map(\.rawValue), ["Cloud.md"])
        XCTAssertEqual(plan.updates.map(\.path.rawValue), ["Linker.md"], "What can be read is updated as ever.")
        let report = try await operations.move(try VaultPath("Target.md"), to: try VaultPath("Renamed.md"), applying: plan)
        XCTAssertEqual(report.notesNotChecked.map(\.rawValue), ["Cloud.md"])
    }

    /// Reported 2026-12-14: with 1,900 notes in iCloud, renaming a note nothing links to took 2 to 3 s,
    /// the file provider asked about each of them. A note the index found in the cloud that is still
    /// a placeholder is counted as not checked without asking.
    func testNotesTheIndexFoundInTheCloudAreNotAskedAboutAgain() async throws {
        let root = try TemporaryVault.make(prefix: "CloudVault", for: self).root.resolvingSymlinksInPath()
        try Data().write(to: root.appendingPathComponent("Target.md"))
        for number in 0..<20 { try Data("[[Target]]".utf8).write(to: root.appendingPathComponent("Cloud \(number).md")) }
        let isInTheCloud: @Sendable (URL) -> Bool = { location in location.lastPathComponent.hasPrefix("Cloud") }
        let indexFolder = try TemporaryVault.make(prefix: "CloudIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"),
                                   cloudFileStatus: CloudFileStatus(isNotDownloaded: isInTheCloud, isDatalessPlaceholder: isInTheCloud))
        _ = try await index.reconcile(root: root)
        let providerQuestions = Mutex(0)
        let operations = VaultFileOperations(store: VaultStore(root: root), index: index, cloudFileStatus: CloudFileStatus(
            isNotDownloaded: { location in providerQuestions.withLock { count in count += 1 }; return isInTheCloud(location) },
            isDatalessPlaceholder: isInTheCloud, requestDownload: { _ in }))

        let plan = try await operations.linkUpdates(forMoving: try VaultPath("Target.md"), to: try VaultPath("Renamed.md"))

        XCTAssertEqual(plan.notesNotChecked.count, 20)
        XCTAssertEqual(providerQuestions.withLock { count in count }, 0)
    }

    /// Reported 2026-12-14: renaming a folder of 107 notes in iCloud, all in the cloud, took 93 s:
    /// each note was downloaded by its read, one after another. All of them are asked for first.
    func testTheNotesAMoveReadsAreAskedForTogetherBeforeTheFirstRead() async throws {
        let (index, root) = try await makeVault(["Linker.md": Data("[[Course/Lecture 1]]".utf8)])
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Course"), withIntermediateDirectories: true)
        for number in 1...3 { try Data("See [[Linker]].".utf8).write(to: root.appendingPathComponent("Course/Lecture \(number).md")) }
        _ = try await index.reconcile(root: root)
        let requested = Mutex<[String]>([])
        let isPlaceholder: @Sendable (URL) -> Bool = { location in location.path.contains("/Course/") }
        let operations = VaultFileOperations(store: VaultStore(root: root), index: index, cloudFileStatus: CloudFileStatus(
            isNotDownloaded: isPlaceholder, isDatalessPlaceholder: isPlaceholder,
            requestDownload: { location in requested.withLock { names in names.append(location.lastPathComponent) } }))

        let plan = try await operations.linkUpdates(forMoving: try VaultPath("Course"), to: try VaultPath("Lectures"))

        XCTAssertEqual(requested.withLock { names in names }, ["Lecture 1.md", "Lecture 2.md", "Lecture 3.md"], "Only the placeholders, in reading order")
        XCTAssertEqual(plan.updates.map(\.path.rawValue), ["Linker.md"])
    }

    /// HUNT-096. A note over the limit with a link to the moved file is named; one without is not.
    func testATooLargeNoteLinkingToTheMovedFileIsReported() async throws {
        let (index, root) = try await makeVault(["Target.md": Data(), "Large.md": oversizedNote(linkingTo: "Target"), "Other large.md": oversizedNote(linkingTo: "Unrelated")])
        let operations = VaultFileOperations(store: VaultStore(root: root), index: index)
        let plan = try await operations.linkUpdates(forMoving: try VaultPath("Target.md"), to: try VaultPath("Renamed.md"))
        XCTAssertEqual(plan.notesNotUpdated, [try VaultPath("Large.md"): .tooLarge])
        XCTAssertEqual(plan.notesNotChecked, [])
    }

    func testANoteNotInUTF8LinkingToTheMovedFileIsReported() async throws {
        var latinNote = Data("[[Target]] caf".utf8)
        latinNote.append(0xE9) // é in Latin-1, which is not valid UTF-8.
        let (index, root) = try await makeVault(["Target.md": Data(), "Latin.md": latinNote])
        let operations = VaultFileOperations(store: VaultStore(root: root), index: index)
        let plan = try await operations.linkUpdates(forMoving: try VaultPath("Target.md"), to: try VaultPath("Renamed.md"))
        XCTAssertEqual(plan.notesNotUpdated, [try VaultPath("Latin.md"): .notText])
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("Latin.md")), latinNote)
    }
}
