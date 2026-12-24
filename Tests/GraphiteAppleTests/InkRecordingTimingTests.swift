/**
 * File: InkRecordingTimingTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: When imported strokes were written: in the saved PDF and after reopening, edits of the ink, changes of the pages and a move of the recording.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import CoreGraphics
import PDFKit
import PencilKit
import XCTest
import GraphiteCore
import NotebookImport
import GraphiteTestSupport
@testable import GraphiteApple

final class InkRecordingTimingTests: XCTestCase {
    private static let importDate = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static let recordingStart = 700_000_000.0
    private static let address = "obsidian://open?vault=Studies&file=Optics%20-%20Lecture.m4a"
    private static let pageSize = CGSize(width: 400, height: 600)

    private struct NoFiles: ImportSourceFiles {
        struct MissingFile: Error {}
        func contents(of file: ImportedSourceFile) throws -> Data { throw MissingFile() }
    }

    private static func stroke(y: Double, writtenAt seconds: Double?, durationSeconds: Double? = nil) -> ImportedStroke {
        let samples = (0..<30).map { sampleIndex in
            ImportedStrokeSample(location: CGPoint(x: 50 + Double(sampleIndex) * 10, y: y), width: 3, force: 1, azimuthRadians: nil, altitudeRadians: nil)
        }
        return ImportedStroke(ink: .pen, color: NotebookImportColor(red: 0, green: 0, blue: 0.6, alpha: 1), samples: samples, outline: nil)
            .written(at: seconds.map { seconds in ImportedWritingTime(recordingIndex: 0, secondsFromRecordingStart: seconds, durationSeconds: durationSeconds) })
    }

    /// Two pages: strokes at 5 and 20 seconds and one from before the recording, then one at 12 seconds.
    private static let twoPages = [[stroke(y: 100, writtenAt: 5, durationSeconds: 0.5), stroke(y: 200, writtenAt: nil), stroke(y: 300, writtenAt: 20)],
                                   [stroke(y: 100, writtenAt: 12)]]

    private func importedPDF(in vault: TemporaryVault, pages: [[ImportedStroke]] = InkRecordingTimingTests.twoPages,
                             addresses: [Int: String] = [0: InkRecordingTimingTests.address]) throws -> URL {
        let paper = ImportedPageBackground.plainColor(NotebookImportColor(red: 1, green: 1, blue: 1, alpha: 1))
        let plan = ImportedRecordingsPlan(recordings: [ImportedRecording(file: ImportedSourceFile(path: try XCTUnwrap(NotebookArchivePath(validating: "Lecture.m4a"))),
                                                                         name: "Lecture", durationSeconds: 60,
                                                                         startDate: Date(timeIntervalSinceReferenceDate: Self.recordingStart))], report: [])
        let destination = vault.location(of: "Optics.pdf")
        _ = try NotebookImportWriter(fileWriter: AtomicFileWriter()).write(
            sourcePageCount: pages.count,
            outcomeForPage: { pageIndex in
                .planned(ImportedPagePlan(sourcePageNumber: pageIndex + 1, sizeInPoints: Self.pageSize, background: paper, strokes: pages[pageIndex], report: []))
            },
            outline: [], sourceFiles: NoFiles(), strokeCreationDate: Self.importDate,
            recordings: ImportedInkRecordings(plan: plan, addresses: addresses, importDate: Self.importDate), to: destination)
        return destination
    }

    private func save(_ edits: [PDFEdit], to location: URL) async throws {
        _ = try await PDFFileService().save(url: location, revision: FileRevision.read(location), edits: edits)
    }

    /// When each stroke of each page was written, as a replay reads it from the file.
    private func seconds(in location: URL) throws -> [[Double?]] {
        let recording = try XCTUnwrap(PDFInkRecordingReader.recordings(at: location).first)
        return try PDFInkRecordingReader.strokeDates(at: location).map { dates in
            dates.map { date in recording.seconds(ofWritingAt: date).map { seconds in (seconds * 100).rounded() / 100 } }
        }
    }

    /// The drawing of the page at `pageIndex` changed by `change` and saved, as the page's canvas saves an edit.
    private func editInk(ofPageAt pageIndex: Int, in location: URL, _ change: (PKDrawing) throws -> PKDrawing) async throws {
        let page = try XCTUnwrap(PDFDocument(url: location)?.page(at: pageIndex))
        var (tracker, drawing) = try XCTUnwrap(PDFPageInkTracker.restoring(try XCTUnwrap(PDFInkGroups.editableGroup(on: page))))
        drawing = try change(drawing)
        let coordinates = try PageCoordinates(cropBox: page.bounds(for: .cropBox), overlaySize: Self.pageSize)
        try await save([.updateInk(tracker.update(for: drawing, pageIndex: pageIndex, coordinates: coordinates))], to: location)
    }

    // MARK: The import

    func testTheSavedPDFSaysWhenEachStrokeWasWrittenAndInWhichRecording() throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let location = try importedPDF(in: vault)
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: location),
                       [InkRecording(address: Self.address, start: Self.recordingStart, lengthSeconds: 60)], "Once, though two pages name it.")
        XCTAssertEqual(try seconds(in: location), [[5, nil, 20], [12]])

        let page = try XCTUnwrap(PDFDocument(url: location)?.page(at: 0))
        let link = try XCTUnwrap(page.annotations.first { annotation in PDFPageManager.inkRecording(of: annotation) != nil })
        XCTAssertEqual(link.type, "Link", "A standard annotation other apps know.")
        XCTAssertFalse(link.shouldDisplay)
        XCTAssertFalse(link.shouldPrint)
        XCTAssertEqual(page.annotations.filter { annotation in annotation.type == "Ink" }.count, 3)

        let drawing = try XCTUnwrap(PDFPageInkTracker.restoring(try XCTUnwrap(PDFInkGroups.editableGroup(on: page)))?.drawing)
        XCTAssertEqual(try XCTUnwrap(drawing.strokes[0].path.last).timeOffset, 0.5, accuracy: 0.001, "As long as the source says it took.")
        XCTAssertEqual(drawing.strokes[1].path.creationDate, Self.importDate.addingTimeInterval(ImportedPageInk.secondsBetweenStrokes),
                       "The page's second stroke, not written during the recording.")
    }

    /// Strokes of one date are one placed signature to the Mac's Sign tool.
    func testStrokesOfOneTimeAreDatedApart() throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let location = try importedPDF(in: vault, pages: [[Self.stroke(y: 100, writtenAt: 60), Self.stroke(y: 200, writtenAt: 60), Self.stroke(y: 300, writtenAt: 60)]])
        XCTAssertEqual(Set(try XCTUnwrap(PDFInkRecordingReader.strokeDates(at: location).first)).count, 3)
        XCTAssertEqual(try seconds(in: location), [[60, 60, 60]], "All of them at the recording's last moment.")
    }

    func testARecordingThatWasNotCopiedIsNotNamed() throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: try importedPDF(in: vault, addresses: [:])), [])
    }

    func testAReplayReadsAPagesInkWithItsTimes() async throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let location = try importedPDF(in: vault)
        let recording = try XCTUnwrap(PDFInkRecordingReader.recordings(at: location).first)
        let read = await InkReplayPageReader(fileLocation: location).ink(ofPageAt: 0, recording: recording)
        let ink = try XCTUnwrap(read)
        XCTAssertEqual(ink.pageSize, Self.pageSize)
        XCTAssertEqual(ink.times.strokeIndicesInWritingOrder, [0, 2])
        XCTAssertEqual(try XCTUnwrap(ink.secondsOfWriting(near: CGPoint(x: 120, y: 304), tolerance: 6)), 20, accuracy: 0.01)
        XCTAssertNil(ink.secondsOfWriting(near: CGPoint(x: 120, y: 200), tolerance: 6), "Writing from another day has no place in the recording.")
        XCTAssertNil(ink.secondsOfWriting(near: CGPoint(x: 120, y: 250), tolerance: 6))
    }

    // MARK: Edits of the ink

    func testMovedAndRecolouredStrokesKeepWhenTheyWereWritten() async throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let location = try importedPDF(in: vault)
        try await editInk(ofPageAt: 0, in: location) { drawing in
            var strokes = drawing.strokes
            strokes[0].transform = CGAffineTransform(translationX: 10, y: 50)
            strokes[2].ink = PKInk(.pen, color: .red)
            return PKDrawing(strokes: strokes)
        }
        XCTAssertEqual(try seconds(in: location), [[5, nil, 20], [12]])
    }

    func testAStrokeCutByTheEraserIsTimedInEveryPiece() async throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let location = try importedPDF(in: vault)
        try await editInk(ofPageAt: 1, in: location) { drawing in
            var touch = PixelEraserTouch(drawing: drawing, width: 12, shownBounds: CGRect(origin: .zero, size: Self.pageSize))
            _ = touch.move(through: stride(from: 80.0, through: 120, by: 4).map { y in CGPoint(x: 200, y: y) }, predicted: [])
            let erased = try XCTUnwrap(touch.erasedDrawing())
            XCTAssertGreaterThan(erased.strokes.count, 1, "The eraser cut the stroke in two.")
            return erased
        }
        let pieces = try seconds(in: location)[1]
        XCTAssertGreaterThan(pieces.count, 1)
        XCTAssertEqual(Set(pieces), [12])
    }

    func testAPageErasedAndWrittenOnAgainStillNamesItsRecording() async throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let location = try importedPDF(in: vault)
        let original = try XCTUnwrap(PDFDocument(url: location)?.page(at: 1))
        let drawing = try XCTUnwrap(PDFPageInkTracker.restoring(try XCTUnwrap(PDFInkGroups.editableGroup(on: original)))?.drawing)
        try await editInk(ofPageAt: 1, in: location) { _ in PKDrawing() }
        XCTAssertEqual(try seconds(in: location)[1], [])
        // Undo puts the strokes back as they were.
        var tracker = PDFPageInkTracker(group: PDFInkGroups.defaultGroup)
        let coordinates = try PageCoordinates(cropBox: original.bounds(for: .cropBox), overlaySize: Self.pageSize)
        try await save([.updateInk(tracker.update(for: drawing, pageIndex: 1, coordinates: coordinates))], to: location)
        XCTAssertEqual(try seconds(in: location), [[5, nil, 20], [12]])
    }

    // MARK: Pages written on while Graphite records

    /// The pages of the PDF, by index, that name a recording at `address`.
    private func pagesNaming(_ address: String, in location: URL) throws -> [Int] {
        let document = try XCTUnwrap(PDFDocument(url: location))
        return (0..<document.pageCount).filter { pageIndex in
            document.page(at: pageIndex)?.annotations.contains { annotation in PDFPageManager.inkRecording(of: annotation)?.address == address } == true
        }
    }

    func testTheWrittenPagesOfAClosedPDFNameTheRecordingOnceAndKeepTheirInk() async throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let location = try importedPDF(in: vault, pages: Self.twoPages + [[Self.stroke(y: 100, writtenAt: nil)]], addresses: [:])
        let recording = try XCTUnwrap(InkRecording(address: Self.address, spans: [
            InkRecordingSpan(start: Self.recordingStart, fileSeconds: 0, lengthSeconds: 8),
            InkRecordingSpan(start: Self.recordingStart + 18, fileSeconds: 8, lengthSeconds: 20),
        ]))
        let strokesBefore = try PDFInkRecordingReader.strokeDates(at: location)

        let didWrite = try await PDFFileService().linkWriting(inPDFAt: location, to: recording)
        XCTAssertTrue(didWrite)
        XCTAssertEqual(try pagesNaming(Self.address, in: location), [0, 1], "The third page has only writing from another day.")
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: location), [recording], "With its pause.")
        XCTAssertEqual(try PDFInkRecordingReader.strokeDates(at: location), strokesBefore)
        XCTAssertEqual(try seconds(in: location), [[5, nil, 10], [8], [nil]], "Written after the pause, and in it.")
        let annotations = try XCTUnwrap(PDFDocument(url: location)?.page(at: 0)).annotations
        XCTAssertNotNil(annotations.last.flatMap(PDFPageManager.inkRecording(of:)), "After the ink, whose places in the page's order stay.")

        let revision = try FileRevision.read(location)
        let didWriteAgain = try await PDFFileService().linkWriting(inPDFAt: location, to: recording)
        XCTAssertFalse(didWriteAgain)
        XCTAssertEqual(try FileRevision.read(location), revision, "Nothing to add: the file is not written.")
    }

    func testAPDFProtectedSinceIsLeftAsItIs() async throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let document = try XCTUnwrap(PDFDocument(url: try importedPDF(in: vault, addresses: [:])))
        let location = vault.location(of: "Protected.pdf")
        XCTAssertTrue(document.write(to: location, withOptions: [.ownerPasswordOption: "made up", .userPasswordOption: "made up too"]))
        let revision = try FileRevision.read(location)
        do {
            _ = try await PDFFileService().linkWriting(inPDFAt: location, to: InkRecording(address: Self.address, start: Self.recordingStart, lengthSeconds: 60))
            XCTFail("A protected PDF was written.")
        } catch { XCTAssertEqual(error as? RecordedWritingError, .passwordProtected) }
        XCTAssertEqual(try FileRevision.read(location), revision)
    }

    /// The link comes after the page's ink, an annotation for each stroke.
    func testTheRecordingOfAPageWithThousandsOfStrokesIsFound() throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let document = try XCTUnwrap(PDFDocument(url: try importedPDF(in: vault, addresses: [:])))
        let page = try XCTUnwrap(document.page(at: 0))
        for index in 0..<PDFTypedAnnotationText.maximumAnnotationsPerPage {
            page.addAnnotation(PDFAnnotation(bounds: CGRect(x: index % 300, y: 10, width: 4, height: 4), forType: .square, withProperties: nil))
        }
        let recording = InkRecording(address: Self.address, start: Self.recordingStart, lengthSeconds: 60)
        try PDFPageManager.apply(.addInkRecording(page: 0, recording: recording), to: document)
        let location = vault.location(of: "Full.pdf")
        XCTAssertTrue(document.write(to: location))
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: location), [recording])
        XCTAssertEqual(PDFTypedAnnotationText.sectionLinks(of: try XCTUnwrap(CGPDFDocument(location as CFURL))).count, 1, "The index finds the PDF when the recording moves.")
    }

    // MARK: Changes of the pages and of the recording

    func testPagesMovedDuplicatedAndTurnedTakeTheirTimingAlong() async throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let location = try importedPDF(in: vault)
        try await save([.move(from: 1, to: 0)], to: location)
        XCTAssertEqual(try seconds(in: location), [[12], [5, nil, 20]])
        try await save([.duplicate(page: 1), .rotate(page: 0, clockwise: true)], to: location)
        XCTAssertEqual(try seconds(in: location), [[12], [5, nil, 20], [5, nil, 20]])
        try await save([.delete(pages: [0, 1])], to: location)
        XCTAssertEqual(try seconds(in: location), [[5, nil, 20]])
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: location).map(\.address), [Self.address])
    }

    func testEveryPageFollowsAMovedRecording() async throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let location = try importedPDF(in: vault)
        let newAddress = "obsidian://open?vault=Studies&file=Audio%2FLecture.m4a"
        let edits = PDFPageManager.sectionLinkEdits(in: try XCTUnwrap(PDFDocument(url: location))) { address in address == Self.address ? newAddress : nil }
        XCTAssertEqual(edits.count, 2)
        try await save(edits, to: location)
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: location), [InkRecording(address: newAddress, start: Self.recordingStart, lengthSeconds: 60)])
        XCTAssertEqual(try seconds(in: location), [[5, nil, 20], [12]])
    }

    func testTheIndexFindsTheRecordingAPDFLinksTo() throws {
        let vault = try TemporaryVault.make(prefix: "InkRecordingTiming", for: self)
        let document = try XCTUnwrap(CGPDFDocument(try importedPDF(in: vault) as CFURL))
        XCTAssertEqual(PDFTypedAnnotationText.inkRecordings(of: document).compactMap { recording in recording.file?.rawValue }, ["Optics - Lecture.m4a"])
    }
}
