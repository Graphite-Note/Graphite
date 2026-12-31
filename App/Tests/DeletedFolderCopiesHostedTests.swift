/**
 * File: DeletedFolderCopiesHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: File recovery on the iPhone and the iPad when a folder is deleted for good: every note of it has a copy with
 *              its last text under its own path, and one comes back from it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class DeletedFolderCopiesHostedTests: XCTestCase {
    /// More notes than are copied together, one of them open with text typed and not saved, and one copied before.
    func testEveryNoteOfAFolderDeletedForGoodHasACopyOfItsLastTextAndComesBackFromIt() async throws {
        let names = (0..<40).map { number in "Course/Week \(number % 4)/Lecture \(number).md" }
        var texts = Dictionary(uniqueKeysWithValues: names.map { name in (name, "# \(name)\nWhat was said about sampling: é, ظ, 😀.\n") })
        // Both are removed after the test, with the copies, which are kept in the device's folders.
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(files: texts.merging(["Other.md": "Not in the folder."]) { text, _ in text }, for: self).root
        let workspace = device.makeWorkspace()
        workspace.preferences.setEnabled(.fileRecovery, true)
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault's index is built", timeoutSeconds: 60) { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        workspace.vaultSettings.deletionMethod = .permanent
        let fileRecovery = try XCTUnwrap(workspace.fileRecovery)

        let copiedBefore = names[7], hourAgo = WallClock.currentDate().addingTimeInterval(-3_600)
        XCTAssertTrue(try fileRecovery.takeSnapshot(of: "An earlier text.", for: VaultPath(copiedBefore), at: hourAgo, minimumInterval: 0))
        let openNote = names[35]
        await workspace.open(try VaultPath(openNote))
        let session = try XCTUnwrap(workspace.markdownSession)
        let textBeforeTyping = session.text
        texts[openNote] = textBeforeTyping + "Typed and not saved."
        session.text = try XCTUnwrap(texts[openNote])
        XCTAssertTrue(session.hasUnsavedChanges)

        await workspace.delete(try VaultPath("Course"))

        XCTAssertNil(workspace.errorMessage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Other.md").path))
        XCTAssertEqual(Set(try fileRecovery.recoverableNotes().map(\.path.rawValue)), Set(names))
        for name in names {
            let copies = try fileRecovery.snapshots(for: VaultPath(name)).map { copy in try fileRecovery.text(of: copy) }
            XCTAssertEqual(copies.first, texts[name], name)
            let earlierCopies = [copiedBefore: ["An earlier text."], openNote: [textBeforeTyping]][name] ?? []
            XCTAssertEqual(Array(copies.dropFirst()), earlierCopies, name)
        }

        let lost = try VaultPath(openNote)
        await workspace.restore(try XCTUnwrap(fileRecovery.snapshots(for: lost).first), of: lost)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent(openNote), encoding: .utf8), texts[openNote])
    }
}
