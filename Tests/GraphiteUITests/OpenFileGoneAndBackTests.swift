/**
 * File: OpenFileGoneAndBackTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: An open file that was deleted says so, and stops saying so once the file is there again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import XCTest
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// A note open in a second window while the first deletes it and brings it back with Undo, or while another branch is
/// checked out and left again: the file is as it was, and only the message that it cannot be read stayed.
@MainActor
final class OpenFileGoneAndBackTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    private func checkMessageGoes(of path: String, in workspace: WorkspaceModel, vault: URL, message: () -> String?) async throws {
        let location = vault.appendingPathComponent(path), awayLocation = vault.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        XCTAssertNil(message())
        try FileManager.default.moveItem(at: location, to: awayLocation)
        addTeardownBlock { try? FileManager.default.removeItem(at: awayLocation) }
        await workspace.checkOpenDocumentsForExternalChanges()
        XCTAssertNotNil(message(), "The file cannot be read.")
        try FileManager.default.moveItem(at: awayLocation, to: location)
        await workspace.checkOpenDocumentsForExternalChanges()
        XCTAssertNil(message(), "The file is there again, as the tab shows it.")
    }

    func testANoteThatCameBackSaysNothingAnyMore() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "Text\n"])
        try await testBed.open("Lecture.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        try await checkMessageGoes(of: "Lecture.md", in: workspace, vault: vault) { note.errorMessage }
    }

    func testACanvasThatCameBackSaysNothingAnyMore() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Board.canvas": #"{"nodes":[],"edges":[]}"#])
        try await testBed.open("Board.canvas", in: workspace)
        let canvas = try XCTUnwrap(workspace.tabDocuments.values.compactMap(\.canvasSession).first)
        try await checkMessageGoes(of: "Board.canvas", in: workspace, vault: vault) { canvas.errorMessage }
    }

    func testAPDFThatCameBackSaysNothingAnyMore() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [:])
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 1).write(to: vault.appendingPathComponent("Slides.pdf"))
        try await testBed.open("Slides.pdf", in: workspace)
        let pdf = try XCTUnwrap(workspace.pdfSession)
        try await checkMessageGoes(of: "Slides.pdf", in: workspace, vault: vault) { pdf.errorMessage }
    }

    func testOnlyTheMessageOfTheCheckGoes() {
        var check = FailedFileCheck()
        var message: String?
        check.report(GraphiteError.invalidFile("It is gone."), in: &message)
        XCTAssertNotNil(message)
        XCTAssertTrue(check.end(whileShowing: message))
        XCTAssertFalse(check.end(whileShowing: message), "Once.")
        check.report(GraphiteError.invalidFile("It is gone."), in: &message)
        message = "The link could not be followed."
        XCTAssertFalse(check.end(whileShowing: message))
        check.report(CancellationError(), in: &message)
        XCTAssertFalse(check.end(whileShowing: message))
    }
}
