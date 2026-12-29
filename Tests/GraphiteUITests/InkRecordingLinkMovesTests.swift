/**
 * File: InkRecordingLinkMovesTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: A recording moved or renamed in Graphite takes the links of the PDF's pages along, and an import names the recordings it copied.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(macOS)
import PDFKit
import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class InkRecordingLinkMovesTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    func testRenamingARecordingRelinksThePDFWrittenDuringIt() async throws {
        let notebooks = try TemporaryVault.make(prefix: "InkRecordingLinkMoves", for: self)
        let notebook = try await InkReplayTestNotebook.make(in: notebooks)
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Contents.md": "# Contents\n", "Optics - Lecture.m4a": "no sound"])
        let location = vault.appendingPathComponent("Optics.pdf")
        try FileManager.default.copyItem(at: notebook.location, to: location)
        await workspace.refreshIndexAndRecordChange(for: [try VaultPath("Optics.pdf")])
        try await waitUntil("the vault is indexed") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        workspace.vaultSettings.updatesLinksAutomatically = true

        await workspace.rename(try VaultPath("Optics - Lecture.m4a"), to: "Week 3")

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: location).map { recording in recording.file?.rawValue }, ["Week 3.m4a"])
        XCTAssertEqual(try PDFInkRecordingReader.strokeDates(at: location).map(\.count), [3, 0, 2], "The writing keeps its times.")
    }
}
#endif
