/**
 * File: PDFSessionSaveRevisionTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: A save replaces the PDF only if it still is the file that was read, and what is added after a save that
 *              wrote the pages anew stands in the file where it was put.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */
import XCTest
import PDFKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// A save replaces the PDF only if it still is the file that was read. When it is not,
/// nothing is written, the edits stay open, and later saves are refused until the person
/// chooses; the baseline the next save replays on moves only after a save succeeded.
@MainActor
final class PDFSessionSaveRevisionTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = try TemporaryVault.make(prefix: "PDFSessionSaveRevision", for: self).root
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        try? FileManager.default.removeItem(at: directory)
    }

    private func makePDF(named filename: String, pageCount: Int, pageOrigin: CGPoint = .zero) throws -> URL {
        let location = directory.appendingPathComponent(filename)
        var mediaBox = CGRect(origin: pageOrigin, size: CGSize(width: 300, height: 400))
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        for pageNumber in 1...pageCount {
            context.beginPDFPage(nil)
            context.fill(CGRect(x: 20, y: 20, width: 10 * pageNumber, height: 10))
            context.endPDFPage()
        }
        context.closePDF()
        return location
    }

    private func highlight() -> PDFMarkup {
        PDFMarkup(name: UUID().uuidString, kind: .highlight, color: .yellow, lineBounds: [CGRect(x: 40, y: 300, width: 100, height: 14)])
    }

    private func markupCount(onPage pageIndex: Int, ofFileAt location: URL) throws -> Int {
        let page = try XCTUnwrap(PDFDocument(url: location)?.page(at: pageIndex))
        return page.annotations.filter { annotation in PDFMarkupKind(annotationType: annotation.type) != nil }.count
    }

    /// Where each highlight of a page of the file stands, from the lower left corner of the page as it is shown.
    private func markupPlaces(onPage pageIndex: Int, ofFileAt location: URL) throws -> [CGPoint] {
        let page = try XCTUnwrap(PDFDocument(url: location)?.page(at: pageIndex))
        let corner = page.bounds(for: .cropBox).origin
        return page.annotations.filter { annotation in PDFMarkupKind(annotationType: annotation.type) != nil }.map { annotation in
            CGPoint(x: (annotation.bounds.minX - corner.x).rounded(), y: (annotation.bounds.minY - corner.y).rounded())
        }
    }

    /// PDFKit writes pages that begin elsewhere than at zero, as many journals' do, to begin there once pages or bookmarks
    /// change; what was added after such a save stood that far off in the file, or outside its page.
    func testWhatIsAddedAfterAPageOrBookmarkChangeWasSavedStandsWhereItWasPutOnAPageThatDoesNotBeginAtZero() async throws {
        let changes: [(name: String, edit: PDFEdit)] = [("Page", .duplicate(page: 1)), ("Bookmark", .bookmark(page: 0, label: "Page 1"))]
        for change in changes {
            let location = try makePDF(named: "\(change.name).pdf", pageCount: 2, pageOrigin: CGPoint(x: -100, y: 70))
            let session = try await PDFSession.open(location)
            func highlight(at place: CGPoint) -> PDFMarkup {
                PDFMarkup(kind: .highlight, color: .yellow, lineBounds: [CGRect(x: -100 + place.x, y: 70 + place.y, width: 80, height: 14)])
            }
            let places = [CGPoint(x: 40, y: 300), CGPoint(x: 60, y: 200), CGPoint(x: 80, y: 100)]
            try session.apply(change.edit)
            try session.apply(.addMarkup(page: 0, markup: highlight(at: places[0])))
            try await session.save()
            for (placeIndex, place) in places.enumerated().dropFirst() {
                try session.apply(.addMarkup(page: 0, markup: highlight(at: place)))
                try await session.save()
                XCTAssertFalse(session.hasUnsavedChanges)
                let marks = try markupPlaces(onPage: 0, ofFileAt: location)
                for expectedPlace in places[...placeIndex] {
                    XCTAssertTrue(marks.contains { mark in abs(mark.x - expectedPlace.x) <= 2 && abs(mark.y - expectedPlace.y) <= 2 },
                                  "\(change.name): \(expectedPlace) in \(marks)")
                }
                XCTAssertEqual(marks.count, placeIndex + 1, "Nothing is saved twice.")
            }
            XCTAssertEqual(PDFDocument(url: location)?.pageCount, session.pageCount)
            let hasChangedExternally = try await session.hasChangedExternally()
            XCTAssertFalse(hasChangedExternally, "The session knows the file it saved.")
            XCTAssertEqual(PDFDocument(url: location)?.page(at: 0)?.bounds(for: .mediaBox).origin, CGPoint(x: -100, y: 70))
        }
    }

    func testAFileChangedBetweenTheEditAndTheSaveIsNotOverwrittenAndTheEditsStay() async throws {
        let location = try makePDF(named: "Notes.pdf", pageCount: 1)
        let session = try await PDFSession.open(location)
        try session.apply(.addMarkup(page: 0, markup: highlight()))
        // Another app replaces the file; no check for external changes ran in between.
        let otherVersion = try Data(contentsOf: makePDF(named: "Other.pdf", pageCount: 3))
        try otherVersion.write(to: location)

        do {
            try await session.save()
            XCTFail("The save must be refused.")
        } catch {
            XCTAssertEqual(error as? GraphiteError, .conflict)
        }
        XCTAssertEqual(try Data(contentsOf: location), otherVersion, "The other version is kept.")
        XCTAssertTrue(session.hasExternalConflict)
        XCTAssertTrue(session.hasUnsavedChanges, "The edits remain.")
        XCTAssertFalse(session.hasFailedSave, "A conflict is not a failed save: the person chooses what happens to the edits.")
        XCTAssertEqual(try markupCount(onPage: 0, ofFileAt: location), 0)
    }

    func testAfterAConflictLaterSavesAreRefusedWithoutWritingAndASeparateCopyKeepsTheEdits() async throws {
        let location = try makePDF(named: "Notes.pdf", pageCount: 1)
        let session = try await PDFSession.open(location)
        try session.apply(.addMarkup(page: 0, markup: highlight()))
        let otherVersion = try Data(contentsOf: makePDF(named: "Other.pdf", pageCount: 2))
        try otherVersion.write(to: location)
        _ = try? await session.save()
        XCTAssertTrue(session.hasExternalConflict)

        for _ in 0..<2 {
            do {
                try await session.save()
                XCTFail("Saving over another version stays refused.")
            } catch {
                XCTAssertEqual(error as? GraphiteError, .conflict)
            }
        }
        XCTAssertEqual(try Data(contentsOf: location), otherVersion)

        var savedLocations: [URL] = []
        session.didSave = { savedLocation in savedLocations.append(savedLocation) }
        let copyLocation = try await session.saveSeparateCopy()
        XCTAssertNotEqual(copyLocation, location)
        XCTAssertEqual(savedLocations, [copyLocation])
        XCTAssertEqual(try markupCount(onPage: 0, ofFileAt: copyLocation), 1, "The copy holds the edits made on the file that was read.")
        XCTAssertEqual(try Data(contentsOf: location), otherVersion, "The other version is still the file.")
    }

    /// The PDF was moved out of its folder while a mark was not saved yet, and put back: the marks stayed unsaved under a
    /// question about two versions, though there is one.
    func testTheConflictEndsAndTheMarksAreSavedWhenTheFileIsPutBack() async throws {
        let location = try makePDF(named: "Notes.pdf", pageCount: 1)
        let session = try await PDFSession.open(location)
        for _ in 0..<2 {
            let isChanged = try await session.hasChangedExternally()
            XCTAssertFalse(isChanged, "Checked once before, so the second round knows the file by its date.")
            try session.apply(.addMarkup(page: 0, markup: highlight()))
            let awayLocation = location.deletingLastPathComponent().appendingPathComponent("Away.pdf")
            try FileManager.default.moveItem(at: location, to: awayLocation)
            do { try await session.save(); XCTFail("There is no file to save in.") } catch {}
            XCTAssertTrue(session.hasExternalConflict)

            try FileManager.default.moveItem(at: awayLocation, to: location)
            let isChangedOnceBack = try await session.hasChangedExternally()
            XCTAssertFalse(isChangedOnceBack)
            XCTAssertFalse(session.hasExternalConflict)
            XCTAssertNil(session.errorMessage)
            try await session.save()
            XCTAssertFalse(session.hasUnsavedChanges)
        }
        XCTAssertEqual(try markupCount(onPage: 0, ofFileAt: location), 2)
    }

    func testAFailedSaveDoesNotMoveTheBaselineSoTheRetryWritesEveryEditOnce() async throws {
        let location = try makePDF(named: "Notes.pdf", pageCount: 2)
        let session = try await PDFSession.open(location)
        try session.apply(.addMarkup(page: 0, markup: highlight()))
        try session.apply(.addMarkup(page: 1, markup: highlight()))
        var savedLocations: [URL] = []
        session.didSave = { savedLocation in savedLocations.append(savedLocation) }

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        do {
            try await session.save()
            XCTFail("The folder is read-only.")
        } catch {
            XCTAssertNotEqual(error as? GraphiteError, .conflict)
        }
        XCTAssertTrue(savedLocations.isEmpty, "Nothing is reported saved.")
        XCTAssertTrue(session.hasFailedSave)
        XCTAssertFalse(session.hasExternalConflict)

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        try await session.save()
        XCTAssertEqual(savedLocations, [location])
        XCTAssertEqual(try markupCount(onPage: 0, ofFileAt: location), 1)
        XCTAssertEqual(try markupCount(onPage: 1, ofFileAt: location), 1)

        // The written file is the new baseline: a later save replays only newer edits.
        try session.apply(.addMarkup(page: 0, markup: highlight()))
        try await session.save()
        XCTAssertEqual(try markupCount(onPage: 0, ofFileAt: location), 2)
        XCTAssertEqual(try markupCount(onPage: 1, ofFileAt: location), 1)
    }

    func testAnEditMadeWhileASaveRunsIsNotLostWhenTheSavedEditsAreDropped() async throws {
        let location = try makePDF(named: "Notes.pdf", pageCount: 1)
        let session = try await PDFSession.open(location)
        try session.apply(.addMarkup(page: 0, markup: highlight()))
        let runningSave = Task { @MainActor in try await session.save() }
        for _ in 0..<5 { await Task.yield() }
        try session.apply(.addMarkup(page: 0, markup: highlight()))
        try await runningSave.value
        try await session.save()

        XCTAssertFalse(session.hasUnsavedChanges)
        XCTAssertEqual(try markupCount(onPage: 0, ofFileAt: location), 2)
    }
}
