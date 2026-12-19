/**
 * File: EmbeddedPDFViewerReloadPlaceTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: An embedded PDF stays on its page, at its zoom, when another device's version replaces the file, and
 *              takes only the pages another device wrote on, keeping its view.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 19/12/2026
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
private final class EmbeddedPDFFileVersion {
    var drawingVersion = 0
}

private struct EmbeddedPDFReloadHost: View {
    let location: URL
    let fileVersion: EmbeddedPDFFileVersion
    let sessions: EmbeddedPDFSessions

    var body: some View {
        EmbeddedPDFViewer(location: location, height: 500, drawingVersion: fileVersion.drawingVersion, openInPane: { _ in })
            .environment(\.embeddedPDFSessions, sessions)
    }
}

@MainActor
final class EmbeddedPDFViewerReloadPlaceTests: XCTestCase {
    private var directory: URL!
    private var windows: [NSWindow] = []

    override func setUp() async throws {
        directory = try TemporaryVault.make(prefix: "EmbeddedPDFReloadPlace", for: self).root
    }

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try? FileManager.default.removeItem(at: directory)
        try await super.tearDown()
    }

    private func pdfData(pageCount: Int) throws -> Data {
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: pageCount)
    }

    /// An embed of `location` in a window of its own, and its session once its view shows.
    private func showEmbed(of location: URL, sessions: EmbeddedPDFSessions, fileVersion: EmbeddedPDFFileVersion,
                           besides probe: PDFSession) async throws -> PDFSession {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        // Swift owns the window; closing it in tearDown must not release it a second time.
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: EmbeddedPDFReloadHost(location: location, fileVersion: fileVersion, sessions: sessions))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the PDF is shown") { sessions.otherSessions(showing: location, besides: probe).first?.pdfView != nil }
        return try XCTUnwrap(sessions.otherSessions(showing: location, besides: probe).first)
    }

    /// Zooms the embed's view out to half its width-fitting scale.
    private func zoomOut(_ session: PDFSession) throws -> CGFloat {
        let pdfView = try XCTUnwrap(session.pdfView)
        pdfView.autoScales = false
        pdfView.scaleFactor = max(pdfView.minScaleFactor, pdfView.scaleFactor / 2)
        return pdfView.scaleFactor
    }

    /// iCloud delivers a PDF annotated on the iPad as a whole new file. The embed read it
    /// again from its first page, so a person reading page 6 on the Mac was sent to the top.
    func testAnEmbedStaysOnItsPageWhenTheFileIsReplaced() async throws {
        let location = directory.appendingPathComponent("Lecture.pdf")
        try pdfData(pageCount: 10).write(to: location)
        let sessions = EmbeddedPDFSessions()
        let fileVersion = EmbeddedPDFFileVersion()
        let probe = try await PDFSession.open(location)
        let firstSession = try await showEmbed(of: location, sessions: sessions, fileVersion: fileVersion, besides: probe)
        let zoomedOutScale = try zoomOut(firstSession)
        firstSession.go(to: 5)
        try await waitUntil("page 6 is at the top") { firstSession.placeToRemember().pageIndex == 5 }

        // Another device's version, written as a sync writes it: a new file in its place.
        let replacement = directory.appendingPathComponent(".Lecture.pdf.sync")
        try pdfData(pageCount: 11).write(to: replacement)
        _ = try FileManager.default.replaceItemAt(location, withItemAt: replacement)
        fileVersion.drawingVersion += 1

        try await waitUntil("the new version is shown") {
            guard let session = sessions.otherSessions(showing: location, besides: probe).first else { return false }
            return session !== firstSession && session.pageCount == 11 && session.pdfView != nil
        }
        let reloadedSession = try XCTUnwrap(sessions.otherSessions(showing: location, besides: probe).first)
        XCTAssertEqual(reloadedSession.currentPageIndex, 5)
        try await waitUntil("page 6 is still at the top") { reloadedSession.placeToRemember().pageIndex == 5 }
        let reloadedView = try XCTUnwrap(reloadedSession.pdfView)
        XCTAssertEqual(reloadedView.scaleFactor, zoomedOutScale, accuracy: 0.001, "The new version's view comes back at the zoom shown.")
        XCTAssertFalse(reloadedView.autoScales)
    }

    /// Reported 2026-12-16 for the PDF's tab (HUNT-438), and the embed did the same: each save of the device written on
    /// read the PDF again whole, so ink on the pages nobody touched was drawn again and the zoom went back to the width.
    func testInkFromAnotherDeviceReplacesOnlyItsPageAndKeepsTheView() async throws {
        let location = directory.appendingPathComponent("Lecture.pdf")
        try pdfData(pageCount: 4).write(to: location)
        let sessions = EmbeddedPDFSessions()
        let fileVersion = EmbeddedPDFFileVersion()
        let probe = try await PDFSession.open(location)
        let session = try await showEmbed(of: location, sessions: sessions, fileVersion: fileVersion, besides: probe)
        let pdfView = try XCTUnwrap(session.pdfView)
        let zoomedOutScale = try zoomOut(session)
        let firstPage = try XCTUnwrap(session.document.page(at: 0))
        let secondPage = try XCTUnwrap(session.document.page(at: 1))

        // The other device writes on the second page, and its save replaces the file here.
        let copy = directory.appendingPathComponent(".Lecture.pdf.sync")
        try FileManager.default.copyItem(at: location, to: copy)
        let otherDevice = try await PDFSession.open(copy)
        let stroke = PortableInkStroke(name: "written elsewhere", segments: [[CGPoint(x: 100, y: 300), CGPoint(x: 300, y: 320)]], width: 3,
                                       red: 0, green: 0, blue: 1, alpha: 1, outline: nil)
        try otherDevice.apply(.updateInk(PDFInkUpdate(pageIndex: 1, group: PDFInkGroups.defaultGroup, removal: .strokes([]),
                                                      addedStrokes: [stroke], editableRecord: nil)))
        try await otherDevice.save()
        _ = try FileManager.default.replaceItemAt(location, withItemAt: copy)
        fileVersion.drawingVersion += 1

        try await waitUntil("the second page is taken from the other device's version") { session.document.page(at: 1) !== secondPage }
        XCTAssertTrue(sessions.otherSessions(showing: location, besides: probe).first === session, "The embed keeps its session.")
        XCTAssertTrue(session.pdfView === pdfView, "The embed keeps its view.")
        XCTAssertTrue(session.document.page(at: 0) === firstPage, "The page nobody wrote on stays.")
        XCTAssertEqual(session.document.page(at: 1)?.annotations.filter { annotation in annotation.type == "Ink" }.count, 1)
        XCTAssertEqual(pdfView.scaleFactor, zoomedOutScale, accuracy: 0.001, "The zoom stays.")
        let changedSinceRead = try await session.hasChangedExternally()
        XCTAssertFalse(changedSinceRead, "The embed edits on the version read from then on.")
    }

    func testAPlaceOnAPageTheNewVersionNoLongerHasIsDropped() {
        let place = PDFPagePlace(pageIndex: 7, fractionFromTop: 0.4)
        XCTAssertEqual(EmbeddedPDFViewer.place(keptThroughReload: place, pageCount: 8), place)
        XCTAssertNil(EmbeddedPDFViewer.place(keptThroughReload: place, pageCount: 7))
        XCTAssertNil(EmbeddedPDFViewer.place(keptThroughReload: nil, pageCount: 7))
    }
}
#endif
