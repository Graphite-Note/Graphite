/**
 * File: EmbeddedPDFViewerLocationChangeTests.swift
 * ------------------------------------------------
 * Layer: Tests
 * Description: An embedded PDF follows its place in the note when that place names another PDF (HUNT-104)
 *              or another page of the same PDF, and shows a PDF whose file arrived or changed after it was opened.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import os
import PDFKit
import SwiftUI
import Vision
import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor @Observable
private final class EmbeddedPDFPlace {
    var location: URL
    var startPageNumber: Int?
    /// Rises when another app or iCloud changes the file.
    var fileVersion = 0
    /// The `fileVersion` the views were last updated for.
    @ObservationIgnored var toldFileVersion = 0

    init(location: URL, startPageNumber: Int? = nil) {
        self.location = location
        self.startPageNumber = startPageNumber
    }
}

private struct EmbeddedPDFPlaceHost: View {
    let place: EmbeddedPDFPlace
    let sessions: EmbeddedPDFSessions

    var body: some View {
        EmbeddedPDFViewer(location: place.location, startPageNumber: place.startPageNumber, drawingVersion: place.fileVersion, openInPane: { _ in })
            .environment(\.embeddedPDFSessions, sessions)
            .onChange(of: place.fileVersion) { _, fileVersion in place.toldFileVersion = fileVersion }
    }
}

/// Holds back every coordinated reading of a file until the test lets it go on, as iCloud does while it brings the file.
private final class HeldFileReadings: NSObject, NSFilePresenter, @unchecked Sendable { // `readings` is only used under its lock.
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let readings = OSAllocatedUnfairLock<[@Sendable () -> Void]>(initialState: [])

    init(of location: URL) {
        presentedItemURL = location
        super.init()
        NSFileCoordinator.addFilePresenter(self)
    }

    var isHoldingOne: Bool { readings.withLock { held in !held.isEmpty } }

    func relinquishPresentedItem(toReader reader: @escaping @Sendable ((@Sendable () -> Void)?) -> Void) {
        readings.withLock { held in held.append { reader(nil) } }
    }

    /// Lets the reading that has waited longest go on.
    func letFirstGoOn() {
        let first = readings.withLock { held in held.isEmpty ? nil : held.removeFirst() }
        first?()
    }

    func letGoOn() {
        let waiting = readings.withLock { held in
            defer { held = [] }
            return held
        }
        for reading in waiting { reading() }
    }

    /// Lets everything go on that waits, and holds nothing back any more.
    func end() {
        NSFileCoordinator.removeFilePresenter(self)
        letGoOn()
    }
}

@MainActor
final class EmbeddedPDFViewerLocationChangeTests: XCTestCase {
    private var directory: URL!
    private var windows: [NSWindow] = []

    override func setUp() async throws {
        directory = try TemporaryVault.make(prefix: "EmbeddedPDFLocationChange", for: self).root
    }

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try? FileManager.default.removeItem(at: directory)
        try await super.tearDown()
    }

    private func makePDF(named name: String, pageCount: Int = 2) throws -> URL {
        let location = directory.appendingPathComponent(name)
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: pageCount).write(to: location)
        return location
    }

    private func show(_ host: EmbeddedPDFPlaceHost) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        // Swift owns the window; closing it in tearDown must not release it a second time.
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: host)
        window.showInvisibly()
        windows.append(window)
    }

    /// The texts the window draws, read from its pixels by the system's text recognition.
    private func drawnTexts() -> [String] {
        guard let view = windows.last?.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return [] }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let picture = bitmap.cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: picture).perform([request]) // Not read: no texts, and the wait for them fails.
        return (request.results ?? []).compactMap { observation in observation.topCandidates(1).first?.string }
    }

    /// Reading blocks are numbered, so a row keeps its place in the view when the note above it changes and
    /// its embed then names another PDF. The viewer showed the old PDF, and annotating saved into it.
    func testAnEmbedShowsTheNewPDFAndReleasesTheOldOneWhenItsLocationChanges() async throws {
        let firstLocation = try makePDF(named: "First.pdf"), secondLocation = try makePDF(named: "Second.pdf")
        let sessions = EmbeddedPDFSessions()
        let place = EmbeddedPDFPlace(location: firstLocation)
        let probe = try await PDFSession.open(firstLocation)
        show(EmbeddedPDFPlaceHost(place: place, sessions: sessions))

        try await waitUntil("the first PDF is shown") { !sessions.otherSessions(showing: firstLocation, besides: probe).isEmpty }

        place.location = secondLocation

        try await waitUntil("the second PDF is shown") { !sessions.otherSessions(showing: secondLocation, besides: probe).isEmpty }
        try await waitUntil("the first PDF is released") { sessions.otherSessions(showing: firstLocation, besides: probe).isEmpty }
    }

    /// The embed goes along with a PDF that another app moved, since the last highlight is saved there. The note still names
    /// the old place: a PDF exported there later never showed, and annotating went into the moved one.
    func testAPDFPutWhereAMovedOneWasIsShown() async throws {
        let location = try makePDF(named: "Slides.pdf"), newLocation = directory.appendingPathComponent("Lecture.pdf")
        let sessions = EmbeddedPDFSessions()
        let place = EmbeddedPDFPlace(location: location)
        let probe = try await PDFSession.open(location)
        show(EmbeddedPDFPlaceHost(place: place, sessions: sessions))
        try await waitUntil("the PDF is shown") { !sessions.otherSessions(showing: location, besides: probe).isEmpty }
        let shownSession = try XCTUnwrap(sessions.otherSessions(showing: location, besides: probe).first)
        try shownSession.apply(.rotate(page: 0, clockwise: true))
        try FileManager.default.moveItem(at: location, to: newLocation)
        let isSavedThere = await shownSession.saveChanges(inFileMovedTo: newLocation)
        XCTAssertTrue(isSavedThere)

        place.fileVersion += 1
        try await waitUntil("the viewer was told of the move") { place.toldFileVersion == place.fileVersion }
        XCTAssertTrue(sessions.otherSessions(showing: newLocation, besides: probe).first === shownSession, "Nothing is at the old place.")
        try shownSession.apply(.rotate(page: 1, clockwise: true))
        _ = try makePDF(named: "Slides.pdf", pageCount: 3)
        place.fileVersion += 1

        try await waitUntil("the PDF at the old place is shown") { sessions.otherSessions(showing: location, besides: probe).first?.pageCount == 3 }
        try await waitUntil("the moved PDF is released") { sessions.otherSessions(showing: newLocation, besides: probe).isEmpty }
        let movedPDF = try XCTUnwrap(PDFDocument(url: newLocation))
        XCTAssertEqual((0..<movedPDF.pageCount).map { pageIndex in movedPDF.page(at: pageIndex)?.rotation }, [90, 90], "What was changed in it is saved.")
    }

    /// Two embeds of one PDF at different pages: with the first taken out of the note, the second takes its row. Its page
    /// is the only thing that changes, as when the page is written anew in the note, and the viewer stayed at the old one.
    func testAnEmbedGoesToTheNewPageWhenOnlyItsPageChanges() async throws {
        let location = try makePDF(named: "Slides.pdf")
        let sessions = EmbeddedPDFSessions()
        let place = EmbeddedPDFPlace(location: location, startPageNumber: 1)
        let probe = try await PDFSession.open(location)
        show(EmbeddedPDFPlaceHost(place: place, sessions: sessions))
        try await waitUntil("the PDF is shown") { sessions.otherSessions(showing: location, besides: probe).first?.pdfView != nil }
        let shownSession = try XCTUnwrap(sessions.otherSessions(showing: location, besides: probe).first)
        XCTAssertEqual(shownSession.currentPageIndex, 0)

        place.startPageNumber = 2

        try await waitUntil("the second page is shown") { shownSession.currentPageIndex == 1 }
        XCTAssertTrue(sessions.otherSessions(showing: location, besides: probe).first === shownSession, "The PDF is not read again for another page")
    }

    /// A note opened before iCloud brought its PDF: "Cannot Show PDF" stayed after the file had arrived, until Try Again.
    func testAPDFThatCouldNotBeReadIsShownOnceItsFileArrives() async throws {
        try await TextRecognitionCapability.requireOnDeviceTextRecognition()
        let probe = try await PDFSession.open(try makePDF(named: "Probe.pdf"))
        let location = directory.appendingPathComponent("Arriving.pdf")
        try Data("Not a PDF yet".utf8).write(to: location)
        let sessions = EmbeddedPDFSessions()
        let place = EmbeddedPDFPlace(location: location)
        show(EmbeddedPDFPlaceHost(place: place, sessions: sessions))
        try await waitUntil("the PDF cannot be shown") { self.drawnTexts().contains { text in text.contains("Cannot Show PDF") } }

        _ = try makePDF(named: "Arriving.pdf")
        place.fileVersion += 1

        try await waitUntil("the PDF is shown") { !sessions.otherSessions(showing: location, besides: probe).isEmpty }
    }

    /// The file arrives while what was there before it is still being read: the reading failed after the change was told,
    /// and nothing read the PDF again.
    func testAPDFThatArrivesDuringTheReadingThatFailsIsReadAgain() async throws {
        let probe = try await PDFSession.open(try makePDF(named: "Probe.pdf"))
        let location = directory.appendingPathComponent("Arriving.pdf")
        try Data("Not a PDF yet".utf8).write(to: location)
        let readings = HeldFileReadings(of: location)
        defer { readings.end() }
        let sessions = EmbeddedPDFSessions()
        let place = EmbeddedPDFPlace(location: location)
        show(EmbeddedPDFPlaceHost(place: place, sessions: sessions))
        try await waitUntil("the file is being read") { readings.isHoldingOne }

        place.fileVersion += 1
        try await waitUntil("the viewer was told of the change") { place.toldFileVersion == place.fileVersion }
        readings.letGoOn()

        try await waitUntil("the file is read again") { readings.isHoldingOne }
        _ = try makePDF(named: "Arriving.pdf")
        readings.letGoOn()
        try await waitUntil("the PDF is shown") { !sessions.otherSessions(showing: location, besides: probe).isEmpty }
    }

    /// The file changes while the version before is being read, and that reading succeeds: the older version stayed.
    func testAPDFThatChangesDuringItsFirstReadingIsShownAsItIsNow() async throws {
        let probe = try await PDFSession.open(try makePDF(named: "Probe.pdf"))
        let location = try makePDF(named: "Changing.pdf", pageCount: 2)
        let readings = HeldFileReadings(of: location)
        defer { readings.end() }
        let sessions = EmbeddedPDFSessions()
        let place = EmbeddedPDFPlace(location: location)
        func shownPageCount() -> Int? { sessions.otherSessions(showing: location, besides: probe).first?.pageCount }
        show(EmbeddedPDFPlaceHost(place: place, sessions: sessions))
        try await waitUntil("the file is being read") { readings.isHoldingOne }
        place.fileVersion += 1
        try await waitUntil("the viewer was told of the change") { place.toldFileVersion == place.fileVersion }
        readings.letGoOn()
        try await waitUntil("the version before is shown") { shownPageCount() == 2 }

        // The viewer was told already, so nothing but its own second look finds the version written now.
        _ = try makePDF(named: "Changing.pdf", pageCount: 3)
        readings.end()

        try await waitUntil("the version now in the file is shown") { shownPageCount() == 3 }
    }

    /// The file changes once more while its newer version takes the place of the one shown: what was told then was about
    /// the version going away, and the PDF stayed one version behind.
    func testAPDFThatChangesWhileItsNewerVersionIsPutInIsShownAsItIsNow() async throws {
        let probe = try await PDFSession.open(try makePDF(named: "Probe.pdf"))
        let location = try makePDF(named: "Changing.pdf", pageCount: 2)
        let sessions = EmbeddedPDFSessions()
        let place = EmbeddedPDFPlace(location: location)
        func shownPageCount() -> Int? { sessions.otherSessions(showing: location, besides: probe).first?.pageCount }
        show(EmbeddedPDFPlaceHost(place: place, sessions: sessions))
        try await waitUntil("the first version is shown") { shownPageCount() == 2 }
        let readings = HeldFileReadings(of: location)
        defer { readings.end() }
        _ = try makePDF(named: "Changing.pdf", pageCount: 3)
        place.fileVersion += 1
        try await waitUntil("the viewer looks at the file") { readings.isHoldingOne }
        readings.letFirstGoOn()
        try await waitUntil("the second version is being read") { readings.isHoldingOne }

        place.fileVersion += 1
        try await waitUntil("the viewer was told of the change") { place.toldFileVersion == place.fileVersion }
        readings.letFirstGoOn()
        try await waitUntil("the second version is shown") { shownPageCount() == 3 }
        _ = try makePDF(named: "Changing.pdf", pageCount: 4)
        readings.end()

        try await waitUntil("the third version is shown") { shownPageCount() == 4 }
    }
}
#endif
