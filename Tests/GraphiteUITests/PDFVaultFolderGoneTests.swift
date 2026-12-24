/**
 * File: PDFVaultFolderGoneTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Marks on a PDF whose vault's folder is gone: nothing makes the folder anew, and the marks stay until it is back.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
import PDFKit
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Seen 2026-12-23: Save a Copy, closing the window and quitting made the folder of a deleted vault again, with nothing in it
/// but the copy. A note's copy is refused there, and its text goes to a draft; a PDF has none, so its marks hold quitting.
@MainActor
final class PDFVaultFolderGoneTests: XCTestCase {
    private struct Bed {
        let window: WorkspaceModel
        let session: PDFSession
        let vault: URL
        /// Where the vault is while it is gone from its place.
        let vaultElsewhere: URL
    }

    func testSavingACopyMakesNoFolderAndKeepsTheMarks() async throws {
        let bed = try await makeBedWithItsVaultGone()

        do {
            _ = try await bed.session.saveSeparateCopy()
            XCTFail("There is nowhere to write it.")
        } catch {
            XCTAssertEqual(error as? SeparateCopyRefusal, .vaultFolderOfPDFIsGone(fileName: "Slides.pdf"))
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: bed.vault.path))
        XCTAssertTrue(bed.session.hasUnsavedChanges)
    }

    func testClosingTheWindowOrQuittingMakesNoFolderAndIsHeldByTheMarks() async throws {
        let bed = try await makeBedWithItsVaultGone()

        let mayClose = await bed.window.saveBeforeClosingWindow()
        let areEditsKept = await bed.window.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: true)

        XCTAssertFalse(mayClose)
        XCTAssertFalse(areEditsKept, "Nothing holds the marks but the open PDF.")
        XCTAssertEqual(bed.window.lossesByQuittingNow().count, 1, "Quitting asks first, and names the PDF.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: bed.vault.path))
    }

    /// The missing file is no other version of the PDF, over which autosave stops until the person chooses one.
    func testTheMarksAreSavedOnceTheFolderIsBack() async throws {
        let bed = try await makeBedWithItsVaultGone()

        do {
            try await bed.session.save()
            XCTFail("The file is gone.")
        } catch {
            XCTAssertEqual(error as? VaultFolderProblem, .isGoneForSaving(fileName: "Slides.pdf"))
        }
        XCTAssertFalse(bed.session.hasExternalConflict)

        try FileManager.default.moveItem(at: bed.vaultElsewhere, to: bed.vault)
        try await bed.session.save()

        XCTAssertFalse(bed.session.hasUnsavedChanges)
        XCTAssertEqual(PDFDocument(url: bed.vault.appendingPathComponent("Slides.pdf"))?.page(at: 0)?.rotation, 90)
    }

    /// A PDF with an unsaved change in a window of its own, and its vault's folder moved away in Finder.
    private func makeBedWithItsVaultGone() async throws -> Bed {
        let vault = try TemporaryVault.make(prefix: "PDFVaultGone", for: self).root.resolvingSymlinksInPath()
        let document = PDFDocument()
        document.insert(PDFPage(), at: 0)
        XCTAssertTrue(document.write(to: vault.appendingPathComponent("Slides.pdf")))
        let window = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await window.openFolderAsVault(vault)
        await window.open(try VaultPath("Slides.pdf"))
        let session = try XCTUnwrap(window.pdfSession)
        let vaultElsewhere = vault.deletingLastPathComponent().appendingPathComponent(vault.lastPathComponent + " elsewhere")
        addTeardownBlock { try? FileManager.default.removeItem(at: vaultElsewhere) } // Moved back by the test, or gone with it.
        try session.apply(.rotate(page: 0, clockwise: true))
        try FileManager.default.moveItem(at: vault, to: vaultElsewhere)
        return Bed(window: window, session: session, vault: vault, vaultElsewhere: vaultElsewhere)
    }
}
