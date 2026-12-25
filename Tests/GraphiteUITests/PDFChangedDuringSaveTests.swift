/**
 * File: PDFChangedDuringSaveTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A PDF that another program writes while Graphite saves or moves it: every place that shows it takes that
 *              version once the save or the move is over.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

#if os(macOS)
import AppKit
import PDFKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor @Observable
private final class EmbeddedPDFChangeCount {
    var count = 0
}

private struct EmbeddedPDFHost: View {
    let location: URL
    let changes: EmbeddedPDFChangeCount
    let sessions: EmbeddedPDFSessions

    var body: some View {
        EmbeddedPDFViewer(location: location, height: 500, drawingVersion: changes.count, openInPane: { _ in })
            .environment(\.embeddedPDFSessions, sessions)
    }
}

/// The report of the other program's version was dropped while a save ran, and nothing looked at the file again: the page went
/// on showing Graphite's version until the file changed once more.
@MainActor
final class PDFChangedDuringSaveTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private let slides = "Slides.pdf"
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        testBed.tearDown()
    }

    private func openedWorkspace() async throws -> (workspace: WorkspaceModel, location: URL) {
        let vault = try testBed.makeVault(files: ["Note.md": "Text\n"])
        let location = vault.appendingPathComponent(slides)
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 2).write(to: location)
        // The folder's own report of the change, half a second later, never comes: each test tells the window once.
        let workspace = try testBed.isolatedDevice().makeWorkspace(clock: ManualClock())
        try await workspace.openFolderAsVault(vault)
        try await testBed.open(slides, in: workspace)
        return (workspace, location)
    }

    private func highlight() -> PDFMarkup {
        PDFMarkup(name: UUID().uuidString, kind: .highlight, color: .yellow, lineBounds: [CGRect(x: 40, y: 300, width: 100, height: 14)])
    }

    /// Another program marks a page of the file as it is now, and puts its version in the file's place.
    private func markWithAnotherProgram(_ location: URL) throws {
        let document = try XCTUnwrap(PDFDocument(url: location))
        let square = PDFAnnotation(bounds: CGRect(x: 100, y: 100, width: 50, height: 50), forType: .square, withProperties: nil)
        try XCTUnwrap(document.page(at: 1)).addAnnotation(square)
        let written = location.deletingLastPathComponent().appendingPathComponent(".written-elsewhere")
        XCTAssertTrue(document.write(to: written))
        _ = try FileManager.default.replaceItemAt(location, withItemAt: written)
    }

    private func showsTheOtherMark(_ session: PDFSession?) -> Bool {
        session?.document.page(at: 1)?.annotations.contains { annotation in annotation.type == "Square" } == true
    }

    func testATabShowsTheVersionWrittenWhileItsSaveRan() async throws {
        let (workspace, location) = try await openedWorkspace()
        let session = try XCTUnwrap(workspace.pdfSession)
        let mark = highlight()
        try session.apply(.addMarkup(page: 0, markup: mark))
        var isReportedDuringSave = false
        session.didSave = { [weak session] _ in
            // The save has written its version, and is not over yet.
            do { try self.markWithAnotherProgram(location) } catch { XCTFail("\(error)") }
            Task {
                isReportedDuringSave = session?.isSaving == true
                await workspace.checkOpenDocumentsForExternalChanges()
            }
        }
        try await session.save()

        try await waitUntil("the other program's mark is shown") { self.showsTheOtherMark(workspace.pdfSession) }
        XCTAssertTrue(isReportedDuringSave)
        XCTAssertEqual(workspace.pdfSession?.document.page(at: 0)?.annotations.map(\.persistentName), [mark.name])
        XCTAssertEqual(workspace.pdfSession?.hasExternalConflict, false)
    }

    /// Coming back to the window and the folder's report look at the file at once. The second to end met an edit made on the
    /// version the first had shown, and asked about two versions that were one.
    func testALookThatEndsLateLeavesTheVersionShownMeanwhile() async throws {
        let (workspace, location) = try await openedWorkspace()
        let session = try XCTUnwrap(workspace.pdfSession)
        let mark = highlight()
        try markWithAnotherProgram(location)
        let (hasRead, readingEnds) = AsyncStream.makeStream(of: Void.self), (letGo, lateLookGoesOn) = AsyncStream.makeStream(of: Void.self)
        let lateLook = Task {
            await workspace.checkOpenDocumentsForExternalChanges(openChangedPDF: { location, password in
                let reading = try await workspace.openPDFSession(at: location, password: password)
                readingEnds.finish()
                for await _ in letGo {}
                return reading
            })
        }
        for await _ in hasRead {}
        await workspace.checkOpenDocumentsForExternalChanges()
        XCTAssertTrue(showsTheOtherMark(workspace.pdfSession))
        try session.apply(.addMarkup(page: 0, markup: mark))
        lateLookGoesOn.finish()
        await lateLook.value

        XCTAssertFalse(session.hasExternalConflict, "The edit was made on the version the file has.")
        try await session.save()
        XCTAssertTrue(showsTheOtherMark(workspace.pdfSession))
        XCTAssertEqual(PDFDocument(url: location)?.page(at: 0)?.annotations.map(\.persistentName), [mark.name])
    }

    /// The move waits for the saves of the PDF and holds the next ones: what looks at the file waits for neither.
    func testATabShowsTheVersionWrittenWhileAMoveHeldItsSaves() async throws {
        let (workspace, location) = try await openedWorkspace()
        let session = try XCTUnwrap(workspace.pdfSession)
        let hold = SavesHeldDuringMove(sessions: [], pdfs: [session], clock: ManualClock())
        try markWithAnotherProgram(location)
        await workspace.checkOpenDocumentsForExternalChanges()
        await hold.waitForSavesInFlight()
        XCTAssertFalse(showsTheOtherMark(workspace.pdfSession), "The file may be leaving its place.")

        hold.release()
        try await waitUntil("the other program's mark is shown") { self.showsTheOtherMark(workspace.pdfSession) }
    }

    func testAPDFShownAgainInItsTabShowsTheVersionWrittenWhileItsSavesWereHeld() async throws {
        let (workspace, location) = try await openedWorkspace()
        let session = try XCTUnwrap(workspace.pdfSession)
        try await testBed.open("Note.md", in: workspace)
        let hold = SavesHeldDuringMove(sessions: [], pdfs: [session], clock: ManualClock())
        try markWithAnotherProgram(location)
        try await testBed.open(slides, in: workspace)
        XCTAssertTrue(workspace.pdfSession === session)

        hold.release()
        try await waitUntil("the other program's mark is shown") { self.showsTheOtherMark(workspace.pdfSession) }
    }

    func testAnEmbedShowsTheVersionWrittenWhileItsSavesWereHeld() async throws {
        let location = try testBed.makeVault(files: [:]).appendingPathComponent(slides)
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 2).write(to: location)
        let sessions = EmbeddedPDFSessions(), changes = EmbeddedPDFChangeCount()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false // Swift owns it.
        window.contentView = NSHostingView(rootView: EmbeddedPDFHost(location: location, changes: changes, sessions: sessions))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the PDF is shown") { sessions.sessions(inside: nil).first?.pdfView != nil }
        let embed = try XCTUnwrap(sessions.sessions(inside: nil).first)

        let hold = SavesHeldDuringMove(sessions: [], pdfs: [embed], clock: ManualClock())
        try markWithAnotherProgram(location)
        changes.count += 1
        try await waitUntil("the embed was told of the change") { embed.wasFileReportedDuringSave }
        hold.release()
        try await waitUntil("the other program's mark is shown") { self.showsTheOtherMark(sessions.sessions(inside: nil).first) }
    }
}
#endif
