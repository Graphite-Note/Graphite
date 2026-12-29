/**
 * File: LeavingVaultTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: What is still under way when the window leaves its vault for another: a name being typed goes to the item it
 *              was typed for, without a question or a wait, and a command goes on in the vault it was given in.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class LeavingVaultTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private let linkedNote = ["Lecture.md": "Text\n", "First.md": "See [[Lecture]].\n"]

    override func tearDown() async throws { testBed.tearDown() }

    private func opened(files: [String: String], clock: any ApplicationClock = LiveApplicationClock()) async throws -> (workspace: WorkspaceModel, vault: URL) {
        let vault = try testBed.makeVault(files: files)
        let workspace = try testBed.isolatedDevice().makeWorkspace(clock: clock)
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        return (workspace, vault)
    }

    /// Types `name` for the note at `path` in its row, and leaves the cursor there.
    private func typeName(_ name: String, for path: String, in workspace: WorkspaceModel) throws {
        // The list on screen fills its rows from the window's listing; there is none here.
        workspace.fileTreeContents.apply(rootEntries: workspace.listings.rootEntries, expandedFolders: workspace.expandedFolders)
        let naming = workspace.fileTreeContents.rowNaming
        naming.attach(to: workspace.fileTreeRowNamingVault)
        naming.isTreeOnScreen = { true }
        workspace.registerFileTreeNaming(naming)
        XCTAssertTrue(naming.beginNaming(.rename(try VaultPath(path))))
        naming.setText(name)
    }

    /// The scan of this launch as it is in the moments after one: not over, with an index complete from an earlier launch.
    private func showScanUnderWay(in workspace: WorkspaceModel) {
        workspace.indexScan.hasFinishedOnAnEarlierLaunch = true
        workspace.indexScan.hasFinished = false
        workspace.indexScan.willStart()
    }

    private func isThere(_ path: String, in vault: URL) -> Bool {
        FileManager.default.fileExists(atPath: vault.appendingPathComponent(path).path)
    }

    private func linksUpdated(in vault: URL) throws -> String {
        MoveMessages.linksUpdatedUnasked(renaming: try VaultPath("Lecture.md"), to: try VaultPath("Seminar.md"), inVaultNamed: vault.lastPathComponent)
    }

    // MARK: Names being typed

    /// "Update links?" went with the vault, unanswered, and the typed name with it.
    func testARenameThatWouldAskAboutLinksIsMadeAsAnotherVaultOpens() async throws {
        let (workspace, vault) = try await opened(files: linkedNote)
        let otherVault = try testBed.makeVault(files: ["Lecture.md": "Another\n"])
        try typeName("Seminar", for: "Lecture.md", in: workspace)

        try await workspace.openFolderAsVault(otherVault)

        XCTAssertNil(workspace.linkUpdateQuestions.current)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(isThere("Seminar.md", in: vault))
        XCTAssertEqual(try testBed.text(of: "First.md", in: vault), "See [[Seminar]].\n")
        XCTAssertTrue(isThere("Lecture.md", in: otherVault))
        XCTAssertEqual(workspace.notice, try linksUpdated(in: vault), "What was not asked is said.")
    }

    /// The vault that opens waited up to ten seconds for the scan of the one being left. This clock never moves on.
    func testAnotherVaultOpensWithoutWaitingForTheScanARenameNeeds() async throws {
        let (workspace, vault) = try await opened(files: linkedNote, clock: ManualClock())
        let otherVault = try testBed.makeVault(files: ["Lecture.md": "Another\n"])
        try typeName("Seminar", for: "Lecture.md", in: workspace)
        showScanUnderWay(in: workspace)

        try await workspace.openFolderAsVault(otherVault)
        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, otherVault.lastPathComponent)
        await workspace.workUnderWay.changesAskedFor.waitUntilAllEnded()

        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(isThere("Seminar.md", in: vault))
        XCTAssertEqual(try testBed.text(of: "First.md", in: vault), "See [[Seminar]].\n")
        XCTAssertTrue(isThere("Lecture.md", in: otherVault))
        XCTAssertEqual(workspace.notice, try linksUpdated(in: vault))
    }

    /// The rename made behind the next vault left the note's recovery copies and its tab under the old name.
    func testWhatIsKeptForTheNoteFollowsARenameMadeBehindTheNextVault() async throws {
        let (workspace, vault) = try await opened(files: ["Lecture.md": "Text\n"], clock: ManualClock())
        try await testBed.open("Lecture.md", in: workspace)
        let copies = try XCTUnwrap(workspace.fileRecovery)
        _ = try copies.takeSnapshot(of: "Older text", for: try VaultPath("Lecture.md"), minimumInterval: 0)
        try typeName("Seminar", for: "Lecture.md", in: workspace)
        showScanUnderWay(in: workspace)

        try await workspace.openFolderAsVault(try testBed.makeVault(files: ["Other.md": ""]))
        await workspace.workUnderWay.changesAskedFor.waitUntilAllEnded()
        await workspace.latestRecoveryWork?.value

        XCTAssertFalse(try copies.snapshots(for: VaultPath("Seminar.md")).isEmpty)
        XCTAssertTrue(try copies.snapshots(for: VaultPath("Lecture.md")).isEmpty)
        try await workspace.openFolderAsVault(vault)
        XCTAssertEqual(workspace.selection, try VaultPath("Seminar.md"))
    }

    /// The same folder chosen again as the next vault, while it is still being read: the rename waits for its index and is
    /// made there. It was refused when the window had not its index back yet.
    func testANameTypedAsTheSameVaultOpensAgainIsKept() async throws {
        let (workspace, vault) = try await opened(files: ["Lecture.md": "Text\n"], clock: ManualClock())
        try typeName("Seminar", for: "Lecture.md", in: workspace)
        showScanUnderWay(in: workspace)

        try await workspace.openFolderAsVault(vault)
        await workspace.workUnderWay.changesAskedFor.waitUntilAllEnded()

        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(isThere("Seminar.md", in: vault))
        XCTAssertFalse(isThere("Lecture.md", in: vault))
    }

    func testARenameAsksAsEverWhenTheVaultStaysOpenAfterAll() async throws {
        let (workspace, vault) = try await opened(files: linkedNote, clock: ManualClock())
        let folderOfTakenName = try testBed.makeVault(files: ["Taken/Note.md": ""])
        try typeName("Seminar", for: "Lecture.md", in: workspace)
        showScanUnderWay(in: workspace)

        do {
            try await workspace.createVault(named: "Taken", in: .pickedFolder(folderOfTakenName))
            XCTFail("A folder of that name is there.")
        } catch {}
        workspace.indexScan.hasFinished = true
        workspace.indexScan.end()
        try await waitUntil("the question about the links") {
            workspace.indexScan.endWaits()
            return workspace.linkUpdateQuestions.current != nil
        }

        XCTAssertTrue(isThere("Lecture.md", in: vault), "Nothing is renamed before the answer.")
        XCTAssertFalse(workspace.vaultLeaving.isUnderWay)
    }

    // MARK: A note's title

    private final class TitleField: NameBeingTyped {
        let keepName: () async -> Void
        init(keepName: @escaping () async -> Void) { self.keepName = keepName }
        func keepNameBeingTyped() async { await keepName() }
    }

    /// The title of a note on the iPad and the iPhone: its field lost the keyboard only once the next vault showed, where
    /// the note at the same path was renamed, or none was.
    func testANameTypedInANotesTitleIsKeptInItsVault() async throws {
        let (workspace, vault) = try await opened(files: ["Lecture.md": "Text\n"])
        let otherVault = try testBed.makeVault(files: ["Lecture.md": "Another\n"])
        try await testBed.open("Lecture.md", in: workspace)
        let renaming = workspace.inlineTitleRenaming(of: try XCTUnwrap(workspace.markdownSession))
        let title = TitleField { _ = await renaming.rename("Seminar") }
        renaming.typingBegan(title)

        try await workspace.openFolderAsVault(otherVault)
        withExtendedLifetime(title) {} // The workspace holds it weakly.

        XCTAssertTrue(isThere("Seminar.md", in: vault))
        XCTAssertTrue(isThere("Lecture.md", in: otherVault))
    }

    func testATitleLeftTooLateRenamesNothingInTheNextVault() async throws {
        let (workspace, vault) = try await opened(files: ["Lecture.md": "Text\n"])
        let otherVault = try testBed.makeVault(files: ["Lecture.md": "Another\n"])
        try await testBed.open("Lecture.md", in: workspace)
        let session = try XCTUnwrap(workspace.markdownSession)
        let renaming = workspace.inlineTitleRenaming(of: session)
        try await workspace.openFolderAsVault(otherVault)

        let nameAfterwards = await renaming.rename("Seminar")

        XCTAssertEqual(nameAfterwards, "Lecture")
        XCTAssertTrue(isThere("Lecture.md", in: vault) && isThere("Lecture.md", in: otherVault))
        XCTAssertFalse(isThere("Seminar.md", in: otherVault))
    }

    // MARK: Commands under way

    /// Another vault opened while the item was being made: the command went on in that one, whose file of the same path it opened.
    func testACommandUnderWayLeavesTheNextVaultAlone() async throws {
        let commands: [(name: String, path: String, run: @MainActor (WorkspaceModel) async -> Void)] = [
            ("New Folder", "Plan", { workspace in await workspace.createFolder(named: "Plan", in: .root) }),
            ("New Note", "Plan.md", { workspace in _ = await workspace.createNote(named: "Plan", in: .root) }),
            ("New Base", "Plan.base", { workspace in await workspace.createBase(named: "Plan", in: .root) }),
            ("New Canvas", "Plan.canvas", { workspace in await workspace.createCanvas(named: "Plan", in: .root) }),
            ("Make a Copy", "Lecture 1.md", { workspace in
                guard let lecture = try? VaultPath("Lecture.md") else { return XCTFail("The path is a valid one.") } // Checked by the failure.
                await workspace.duplicate(lecture)
            })
        ]
        for command in commands {
            let (workspace, vault) = try await opened(files: ["Lecture.md": "Text\n"])
            let otherVault = try testBed.makeVault(files: [
                "Lecture.md": "Another\n", "Lecture 1.md": "", "Plan.md": "", "Plan.base": "views: []\n", "Plan.canvas": "{}", "Plan/Note.md": ""
            ])
            // Both wait for the main actor, so the second runs when the first waits for the vault's folder: its store is
            // another actor, whose answer comes behind both.
            let running = Task { await command.run(workspace) }
            let switching = Task { workspace.store = VaultStore(root: otherVault) }
            await switching.value
            await running.value

            XCTAssertNil(workspace.selection, command.name)
            XCTAssertEqual(workspace.expandedFolders, [], command.name)
            XCTAssertNil(workspace.errorMessage, command.name)
            if command.name != "Make a Copy" { XCTAssertTrue(isThere(command.path, in: vault), command.name) }
        }
    }
}
