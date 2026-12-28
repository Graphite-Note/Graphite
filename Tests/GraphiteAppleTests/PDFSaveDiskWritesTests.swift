/**
 * File: PDFSaveDiskWritesTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Saving a PDF writes it to the disk once, and writes the same file whether it was held in memory or not.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import XCTest
import PDFKit
import PencilKit
import CoreGraphics
import GraphiteCore
@testable import GraphiteApple
import GraphiteTestSupport

/// HUNT-2028: PDFKit's file was written to the disk, then compacted into a second one beside it, so an evening of writing
/// in a PDF, saved two seconds after each pause, wrote it twice each time. iPadOS reported 1 GB in a day.
final class PDFSaveDiskWritesTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = try TemporaryVault.make(prefix: "PDFSaveDiskWrites", for: self).root
    }

    /// A PDF of a few megabytes, whose pages are pictures that cannot be compressed.
    private func makePDF(pageCount: Int = 3) throws -> URL {
        let location = directory.appendingPathComponent("Pictures.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 500, height: 700)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        for pageNumber in 1...pageCount {
            context.beginPDFPage(nil)
            context.draw(try noiseImage(seed: UInt64(pageNumber)), in: CGRect(x: 0, y: 0, width: 500, height: 350))
            context.endPDFPage()
        }
        context.closePDF()
        return location
    }

    private func noiseImage(seed: UInt64) throws -> CGImage {
        let width = 1_000, height = 700
        var state = seed
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for byteIndex in pixels.indices where byteIndex % 4 != 3 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            pixels[byteIndex] = UInt8(truncatingIfNeeded: state >> 33)
        }
        return try pixels.withUnsafeMutableBytes { buffer in
            try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        }
    }

    /// The bytes of files this process has changed so far, which iPadOS counts against an app.
    private func bytesWrittenByThisProcess() throws -> Int {
        var usage = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        XCTAssertEqual(status, 0)
        return Int(usage.ri_logical_writes)
    }

    private func fileSize(_ location: URL) throws -> Int { try Data(contentsOf: location, options: .alwaysMapped).count }

    /// Strokes written on the first page. Compaction leaves PDFKit's markup copies of them out, so the file is written anew:
    /// an edit with nothing to leave out, such as a page turned, was always written once.
    private func inkUpdate(of location: URL) throws -> PDFInkUpdate {
        let page = try XCTUnwrap(PDFDocument(url: location)?.page(at: 0))
        let coordinates = try PageCoordinates(cropBox: page.bounds(for: .cropBox), overlaySize: page.bounds(for: .cropBox).size)
        var tracker = PDFPageInkTracker(group: PDFInkGroups.newGroup(on: page))
        return tracker.update(for: DenseHandwritingNotebook.drawing(strokeCount: 20), pageIndex: 0, coordinates: coordinates)
    }

    private func holdsMarkupCopies(_ location: URL) throws -> Bool { try Data(contentsOf: location).range(of: Data("AAPL:AKExtras".utf8)) != nil }

    func testASaveOfInkWritesThePDFToTheDiskOnce() async throws {
        let location = try makePDF()
        let snapshot = directory.appendingPathComponent("Snapshot.pdf")
        let revision = try FileRevision.read(location), update = try inkUpdate(of: location)
        let writtenBefore = try bytesWrittenByThisProcess()
        _ = try await PDFFileService().save(url: location, revision: revision, edits: [.updateInk(update)], savedSnapshotDestination: snapshot)
        let written = try bytesWrittenByThisProcess() - writtenBefore, size = try fileSize(location)
        XCTAssertGreaterThan(size, 4_000_000, "Large enough for the PDF itself to be most of what is written.")
        XCTAssertLessThan(Double(written), Double(size) * 1.5, "\(written) bytes written to save a PDF of \(size)")
        XCTAssertFalse(try holdsMarkupCopies(location), "Compaction had something to leave out.")
        XCTAssertEqual(PDFDocument(url: location)?.page(at: 0)?.annotations.count, 20)
        XCTAssertEqual(try Data(contentsOf: snapshot), try Data(contentsOf: location), "The next baseline is the file as saved.")
    }

    func testAPDFTooLargeToHoldInMemoryIsSavedTheSame() throws {
        let location = try makePDF(), update = try inkUpdate(of: location)
        func saved(named filename: String, largestFileHeldInMemory: Int) throws -> URL {
            let document = try XCTUnwrap(PDFDocument(url: location))
            PDFPageManager.prepareForWriting(document)
            try PDFPageManager.replay([.updateInk(update)], on: document)
            let destination = directory.appendingPathComponent(filename)
            XCTAssertTrue(PDFFileService.write(document, to: destination, largestFileHeldInMemory: largestFileHeldInMemory))
            return destination
        }
        let held = try saved(named: "Held.pdf", largestFileHeldInMemory: .max), throughTheDisk = try saved(named: "Disk.pdf", largestFileHeldInMemory: 0)
        XCTAssertEqual(try fileSize(held), try fileSize(throughTheDisk))
        for file in [held, throughTheDisk] {
            let document = try XCTUnwrap(PDFDocument(url: file))
            XCTAssertEqual(document.pageCount, 3)
            XCTAssertEqual(document.page(at: 0)?.annotations.count, 20)
            XCTAssertFalse(try holdsMarkupCopies(file))
        }
        let leftBehind = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix("-compacted.pdf") }
        XCTAssertEqual(leftBehind, [])
    }
}
