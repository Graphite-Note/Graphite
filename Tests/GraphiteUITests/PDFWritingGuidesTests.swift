/**
 * File: PDFWritingGuidesTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Writing guides chosen for one PDF show on that PDF alone, in its tab and in notes that embed it, also after a
 *              move and after Graphite quits.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import XCTest
import PDFKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PDFWritingGuidesTests: XCTestCase {
    private let squared = WritingGuides(pattern: .squared, spacing: .wide)

    func testGuidesAreRememberedForOnePDFOfOneVault() throws {
        let defaults = try IsolatedDeviceState.make(prefix: "PDFWritingGuides", for: self).preferences
        let vault = UUID(), otherVault = UUID()
        let notebook = try VaultPath("Notebook.pdf"), slides = try VaultPath("Slides.pdf")
        func guides(of path: VaultPath, in vault: UUID, _ store: WritingGuideStore) -> PDFWritingGuides {
            let guides = PDFWritingGuides()
            guides.place = store.guides(ofPDFAt: path, inVault: vault)
            return guides
        }
        let store = WritingGuideStore(defaults: defaults)
        let inTab = guides(of: notebook, in: vault, store), inEmbed = guides(of: notebook, in: vault, store)
        inTab.chosen = squared
        XCTAssertEqual(inEmbed.chosen, squared, "Another view of the same PDF shows them at once.")
        XCTAssertEqual(guides(of: slides, in: vault, store).chosen, .plain)
        XCTAssertEqual(guides(of: notebook, in: otherVault, store).chosen, .plain)

        let nextLaunch = WritingGuideStore(defaults: defaults)
        XCTAssertEqual(guides(of: notebook, in: vault, nextLaunch).chosen, squared)
        nextLaunch.followMove(from: notebook, to: try VaultPath("Course/Notebook.pdf"), inVault: vault)
        XCTAssertEqual(guides(of: try VaultPath("Course/Notebook.pdf"), in: vault, nextLaunch).chosen, squared)
        nextLaunch.forgetVault(vault)
        XCTAssertNil(defaults.data(forKey: WritingGuideStore.key(for: vault)))
        XCTAssertEqual(guides(of: try VaultPath("Course/Notebook.pdf"), in: vault, nextLaunch).chosen, .plain)
    }

    /// Two PDFs open in one vault, as on the two sides of a split (issue #403).
    func testTwoOpenPDFsHaveGuidesOfTheirOwn() async throws {
        let paper = try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 1)
        let vault = try TemporaryVault.make(prefix: "PDFWritingGuides", for: self)
        try vault.writeFile("Notebook.pdf", data: paper)
        try vault.writeFile("Slides.pdf", data: paper)
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault.root)
        let notebook = try await workspace.openPDFSession(at: vault.location(of: "Notebook.pdf"), password: nil)
        let slides = try await workspace.openPDFSession(at: vault.location(of: "Slides.pdf"), password: nil)
        notebook.writingGuides.chosen = squared
        XCTAssertEqual(slides.writingGuides.chosen, .plain)
        let openedAgain = try await workspace.openPDFSession(at: vault.location(of: "Notebook.pdf"), password: nil)
        XCTAssertEqual(openedAgain.writingGuides.chosen, squared)
        workspace.followMoveInPlaces(from: try VaultPath("Notebook.pdf"), to: try VaultPath("Slides 2.pdf"))
        XCTAssertEqual(workspace.writingGuidesPlace(ofPDFAt: try VaultPath("Slides 2.pdf")).map { place in
            let guides = PDFWritingGuides()
            guides.place = place
            return guides.chosen
        }, squared)
        XCTAssertFalse(notebook.writingGuides.chosen.paper.appearsInSavedDrawing, "Guides are never part of the file.")
    }

    /// An open PDF goes on at its new place when it or its folder is renamed, and so do its guides.
    func testAnOpenPDFKeepsItsGuidesWhenItOrItsFolderIsRenamed() async throws {
        let paper = try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 1)
        let vault = try TemporaryVault.make(prefix: "PDFWritingGuides", for: self)
        try vault.writeFile("Course/Notebook.pdf", data: paper)
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault.root)
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished }
        await workspace.open(try VaultPath("Course/Notebook.pdf"))
        let session = try XCTUnwrap(workspace.pdfSession)
        session.writingGuides.chosen = squared
        await workspace.rename(try VaultPath("Course/Notebook.pdf"), to: "Exercises")
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(session.location.lastPathComponent, "Exercises.pdf")
        XCTAssertTrue(workspace.pdfSession === session, "The PDF stays open.")
        XCTAssertEqual(session.writingGuides.chosen, squared)
        await workspace.rename(try VaultPath("Course"), to: "Archive")
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.vaultPath(for: session.location), try VaultPath("Archive/Exercises.pdf"))
        XCTAssertEqual(session.writingGuides.chosen, squared)

        let ruled = WritingGuides(pattern: .ruled, spacing: .standard)
        session.writingGuides.chosen = ruled
        let openedAgain = try await workspace.openPDFSession(at: vault.location(of: "Archive/Exercises.pdf"), password: nil)
        XCTAssertEqual(openedAgain.writingGuides.chosen, ruled, "Guides chosen after the move are remembered for the new place.")
    }

    /// The same PDF on both sides of a split (issue #403): each side goes on showing the guides chosen on it.
    func testGuidesChosenOnOneSideLeaveTheOtherSides() async throws {
        let vault = try TemporaryVault.make(prefix: "PDFWritingGuides", for: self)
        try vault.writeFile("Notebook.pdf", data: PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 1))
        let session = try await PDFSession.open(vault.location(of: "Notebook.pdf"))
        let left = session.viewerInUse, right = PDFSessionViewer()
        session.use(right)
        XCTAssertEqual(session.shownViewers.count, 2)
        session.chooseWritingGuides(squared, in: left)
        XCTAssertEqual(session.writingGuides(in: left), squared)
        XCTAssertEqual(session.writingGuides(in: right), .plain)
        let ruled = WritingGuides(pattern: .ruled, spacing: .standard)
        session.chooseWritingGuides(ruled, in: right)
        XCTAssertEqual(session.writingGuides(in: left), squared)
        XCTAssertEqual(session.writingGuides(in: right), ruled)
        XCTAssertEqual(session.writingGuides.chosen, ruled, "The PDF remembers the last ones chosen.")
    }

    func testAPDFOutsideAVaultKeepsItsGuidesWhileItIsOpen() {
        let guides = PDFWritingGuides()
        XCTAssertEqual(guides.chosen, .plain)
        guides.chosen = squared
        XCTAssertEqual(guides.chosen, squared)
    }
}
