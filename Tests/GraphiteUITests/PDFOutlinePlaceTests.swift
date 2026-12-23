/**
 * File: PDFOutlinePlaceTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: An entry of a PDF's outline, chosen beside its pages, shows the place on the page the entry names, not
 *              only the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import GraphiteApple
import GraphiteTestSupport
import PDFKit
import XCTest
@testable import GraphiteUI

#if os(macOS)
@MainActor
final class PDFOutlinePlaceTests: XCTestCase {
    /// Seven pages of 600 × 800 points, the third turned a quarter, the fifth cropped and the sixth both, a seventh below them, and an outline as other apps write it. Every entry
    /// is at the top level, one after the other.
    private func makePDF(destinations: [(title: String, destination: String)]) throws -> URL {
        let firstEntryNumber = 11
        var objects = [
            "<< /Type /Catalog /Pages 2 0 R /Outlines 10 0 R >>",
            "<< /Type /Pages /Kids [3 0 R 4 0 R 5 0 R 6 0 R 7 0 R 8 0 R 9 0 R] /Count 7 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /Rotate 90 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /CropBox [50 100 550 700] >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /CropBox [50 100 550 700] /Rotate 90 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] >>",
            "<< /Type /Outlines /First \(firstEntryNumber) 0 R /Last \(firstEntryNumber + destinations.count - 1) 0 R /Count \(destinations.count) >>",
        ]
        for (entryIndex, entry) in destinations.enumerated() {
            let number = firstEntryNumber + entryIndex
            let previous = entryIndex > 0 ? " /Prev \(number - 1) 0 R" : ""
            let next = entryIndex < destinations.count - 1 ? " /Next \(number + 1) 0 R" : ""
            objects.append("<< /Title (\(entry.title)) /Parent 10 0 R /Dest [\(entry.destination)]\(previous)\(next) >>")
        }
        var text = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (objectIndex, object) in objects.enumerated() {
            offsets.append(text.utf8.count)
            text += "\(objectIndex + 1) 0 obj\n\(object)\nendobj\n"
        }
        let crossReferenceOffset = text.utf8.count
        text += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { text += String(format: "%010d 00000 n \n", offset) }
        text += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(crossReferenceOffset)\n%%EOF\n"
        let location = try TemporaryVault.make(prefix: "PDFOutlinePlace", for: self).root.appendingPathComponent("Textbook.pdf")
        try Data(text.utf8).write(to: location)
        return location
    }

    private struct Fixture {
        let session: PDFSession
        let viewer: PDFSessionViewer
        let view: GraphiteMacPDFView
    }

    private func makeFixture(destinations: [(title: String, destination: String)]) async throws -> Fixture {
        let session = try await PDFSession.open(try makePDF(destinations: destinations))
        let viewer = PDFSessionViewer()
        session.use(viewer)
        let view = GraphiteMacPDFView(frame: CGRect(x: 0, y: 0, width: 400, height: 260))
        view.document = session.document
        view.autoScales = true
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        addTeardownBlock { @MainActor in window.close() }
        view.layoutSubtreeIfNeeded()
        viewer.view = view
        return Fixture(session: session, viewer: viewer, view: view)
    }

    /// The place at the top of the view after the entry was chosen, measured down its page as shown.
    private func distanceDownThePage(ofEntry entryIndex: Int, in fixture: Fixture) async throws -> (pageIndex: Int, distance: CGFloat) {
        let session = fixture.session, view = fixture.view
        session.go(to: 0, in: fixture.viewer)
        let entry = session.outlineEntries[entryIndex]
        session.go(to: entry, in: fixture.viewer)
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        for _ in 0..<5 { await Task.yield() }
        XCTAssertNil(fixture.viewer.linkedPlaceRequest)
        let pageIndex = try XCTUnwrap(entry.pageIndex)
        let page = try XCTUnwrap(session.document.page(at: pageIndex))
        let pageFrame = view.convert(page.bounds(for: .cropBox), from: page)
        return (session.currentPageIndex, (pageFrame.maxY - view.bounds.maxY) / view.scaleFactor)
    }

    /// PDFKit gives only the page of an entry that names a height, a rectangle or an upright edge.
    func testAnEntryThatNamesAHeightOrARectangleShowsItFromItsTop() async throws {
        let fixture = try await makeFixture(destinations: [
            ("1 A height", "4 0 R /FitH 400"), ("2 A rectangle", "4 0 R /FitR 72 100 300 500"), ("3 An upright edge", "4 0 R /FitV 72"),
            ("4 No height", "4 0 R /FitH null"), ("5 An upright edge of a turned page", "5 0 R /FitV 300"),
        ])
        // The first asks for a page laid out for the first time.
        _ = try await distanceDownThePage(ofEntry: 0, in: fixture)
        for (entryIndex, expectedDistance) in [(0, 400), (1, 300), (4, 300)] as [(Int, CGFloat)] {
            let shown = try await distanceDownThePage(ofEntry: entryIndex, in: fixture)
            XCTAssertEqual(shown.distance, expectedDistance, accuracy: 4, fixture.session.outlineEntries[entryIndex].label)
        }
        for entryIndex in [2, 3] {
            let shown = try await distanceDownThePage(ofEntry: entryIndex, in: fixture)
            XCTAssertEqual(shown.pageIndex, 1)
            XCTAssertLessThan(abs(shown.distance), 20, fixture.session.outlineEntries[entryIndex].label)
        }
        // The file's first entry is no longer the outline's: it is not taken for the one now in its place.
        fixture.session.document.outlineRoot?.child(at: 0)?.removeFromParent()
        let item = try XCTUnwrap(fixture.session.document.outlineRoot?.child(at: 0)), page = try XCTUnwrap(item.destination?.page)
        XCTAssertNil(PDFOutlineFilePlace.point(ofEntryAt: [0], labelled: item.label, on: page, in: fixture.session.document))
        XCTAssertFalse(fixture.session.hasUnsavedChanges, "Going to a place changes nothing in the PDF.")
    }

    func testAnOutlineEntryShowsThePlaceItNames() async throws {
        let fixture = try await makeFixture(destinations: [
            ("1.2 Low on the page", "4 0 R /XYZ 72 400 null"), ("1.3 Without a side", "4 0 R /XYZ null 500 null"), ("2 The page", "4 0 R /Fit"),
            ("Page 2", "4 0 R /XYZ 0 400 null"), ("3 On a turned page", "5 0 R /XYZ 300 700 null"), ("4 Damaged", "4 0 R /XYZ 72 9000 null"),
            ("5 On a cropped page", "7 0 R /XYZ 72 400 null"), ("6 On a cropped, turned page", "8 0 R /XYZ 300 600 null"),
        ])
        let session = fixture.session
        // The first asks for a page laid out for the first time.
        _ = try await distanceDownThePage(ofEntry: 0, in: fixture)
        let lowOnThePage = try await distanceDownThePage(ofEntry: 0, in: fixture)
        XCTAssertEqual(lowOnThePage.pageIndex, 1)
        XCTAssertEqual(lowOnThePage.distance, 400, accuracy: 4)
        let withoutASide = try await distanceDownThePage(ofEntry: 1, in: fixture)
        XCTAssertEqual(withoutASide.distance, 300, accuracy: 4)
        let onATurnedPage = try await distanceDownThePage(ofEntry: 4, in: fixture)
        XCTAssertEqual(onATurnedPage.pageIndex, 2)
        XCTAssertEqual(onATurnedPage.distance, 300, accuracy: 4)
        let onACroppedPage = try await distanceDownThePage(ofEntry: 6, in: fixture)
        XCTAssertEqual(onACroppedPage.pageIndex, 4)
        XCTAssertEqual(onACroppedPage.distance, 300, accuracy: 4)
        let onACroppedTurnedPage = try await distanceDownThePage(ofEntry: 7, in: fixture)
        XCTAssertEqual(onACroppedTurnedPage.pageIndex, 5)
        XCTAssertEqual(onACroppedTurnedPage.distance, 250, accuracy: 4)
        for entryIndex in [2, 3, 5] {
            let pageAlone = try await distanceDownThePage(ofEntry: entryIndex, in: fixture)
            XCTAssertEqual(pageAlone.pageIndex, 1)
            XCTAssertLessThan(abs(pageAlone.distance), 20, "\(session.outlineEntries[entryIndex].label) shows its page from the top.")
        }
        XCTAssertFalse(session.hasUnsavedChanges, "Going to a place changes nothing in the PDF.")
    }
}
#endif
