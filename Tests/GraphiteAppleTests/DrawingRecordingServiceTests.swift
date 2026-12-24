/**
 * File: DrawingRecordingServiceTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A drawing's file is given the recording it was written during, or a moved recording's address, and shows what it showed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CoreGraphics
import ImageIO
import PencilKit
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteApple

final class DrawingRecordingServiceTests: XCTestCase {
    private static let start = 700_000_000.0
    private let lecture = InkRecording(address: "obsidian://open?vault=Studies&file=Lecture.m4a", start: start, lengthSeconds: 60)

    private func stroke(y: Double, at seconds: Double) -> PKStroke {
        let points = (0..<10).map { pointIndex in
            PKStrokePoint(location: CGPoint(x: 60 + Double(pointIndex) * 8, y: y), timeOffset: Double(pointIndex) * 0.02, size: CGSize(width: 4, height: 4),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black),
                        path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: Self.start + seconds)))
    }

    private func savedDrawing(_ format: DrawingFormat, writtenAt seconds: [Double], recordings: [InkRecording] = [], in vault: TemporaryVault) throws -> URL {
        let drawing = PKDrawing(strokes: seconds.enumerated().map { index, seconds in stroke(y: 100 + Double(index) * 40, at: seconds) })
        let payload = DrawingPayload(width: 400, height: 200, background: .ivory, strokes: drawing.dataRepresentation(), inkRecordings: recordings)
        let location = vault.location(of: "Sketch.\(format.fileExtension)")
        try encode(format: format, payload: payload).write(to: location)
        return location
    }

    private func encode(format: DrawingFormat, payload: DrawingPayload) throws -> Data {
        let drawing = VectorDrawing(size: CGSize(width: 400, height: 200), background: .ivory, shapes: [])
        switch format {
        case .svg: return try SVGDrawingFile.encode(drawing, payload: payload)
        case .pdf: return try PDFDrawingFile.encode(drawing, payload: payload)
        case .png:
            let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 6))
            return try GraphitePNG.encode(imageData: try ImageEncoding.pngData(from: try XCTUnwrap(context.makeImage())), drawing: payload)
        }
    }

    private func payload(at location: URL, _ format: DrawingFormat) throws -> DrawingPayload {
        try XCTUnwrap(DrawingMetadataReader.readMetadata(Data(contentsOf: location), format: format).payload)
    }

    /// The pixels a picture viewer shows of a PNG, or a page of a PDF.
    private func pixels(at location: URL, _ format: DrawingFormat) throws -> Data {
        let image: CGImage
        switch format {
        case .png:
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(location as CFURL, nil))
            image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        case .pdf:
            let page = try XCTUnwrap(CGPDFDocument(location as CFURL)?.page(at: 1)), box = page.getBoxRect(.cropBox)
            let context = try XCTUnwrap(CGContext(data: nil, width: Int(box.width), height: Int(box.height), bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.drawPDFPage(page)
            image = try XCTUnwrap(context.makeImage())
        case .svg:
            // Everything around the editing data, which no viewer shows.
            let text = try String(contentsOf: location, encoding: .utf8)
            let metadata = try XCTUnwrap(text.range(of: "<metadata")), end = try XCTUnwrap(text.range(of: "</metadata>"))
            return Data((text[..<metadata.lowerBound] + text[end.upperBound...]).utf8)
        }
        return try XCTUnwrap(image.dataProvider?.data as Data?)
    }

    // MARK: Naming a recording

    func testAClosedDrawingNamesTheRecordingAndShowsWhatItShowedInEveryFormat() async throws {
        for format in DrawingFormat.allCases {
            let vault = try TemporaryVault.make(prefix: "DrawingRecording", for: self)
            let location = try savedDrawing(format, writtenAt: [-30, 5], in: vault)
            let before = try payload(at: location, format), pixelsBefore = try pixels(at: location, format), revision = try FileRevision.read(location)
            XCTAssertEqual(before.inkRecordings, [])
            XCTAssertEqual(DrawingMetadataReader.inkRecordings(atCoordinatedLocation: location), [])

            let rewritten = try await DrawingRecordingService().linkWriting(inDrawingAt: location, to: lecture)

            XCTAssertEqual(rewritten, RewrittenDrawing(previousRevision: revision, revision: try FileRevision.read(location)), "\(format)")
            let after = try payload(at: location, format)
            XCTAssertEqual(after.inkRecordings, [lecture], "\(format)")
            XCTAssertEqual(after.replacingInkRecordings([]), before, "Nothing else of the editing data changed: \(format)")
            XCTAssertEqual(try pixels(at: location, format), pixelsBefore, "\(format)")
            XCTAssertEqual(DrawingMetadataReader.inkRecordings(atCoordinatedLocation: location), [lecture], "\(format)")
            XCTAssertNoThrow(try PKDrawing(data: after.strokes))
        }
    }

    func testADrawingNamesARecordingOnceAndNoneItWasNotWrittenDuring() async throws {
        for format in DrawingFormat.allCases {
            let vault = try TemporaryVault.make(prefix: "DrawingRecording", for: self), service = DrawingRecordingService()
            let location = try savedDrawing(format, writtenAt: [-30, 5], in: vault)
            let other = InkRecording(address: "obsidian://open?vault=Studies&file=Other.m4a", start: Self.start + 1_000, lengthSeconds: 60)
            let before = try Data(contentsOf: location)
            let unnamed = try await service.linkWriting(inDrawingAt: location, to: other)
            XCTAssertNil(unnamed)
            XCTAssertEqual(try Data(contentsOf: location), before, "The file is left alone: \(format)")
            let named = try await service.linkWriting(inDrawingAt: location, to: lecture)
            XCTAssertNotNil(named)
            let again = try await service.linkWriting(inDrawingAt: location, to: lecture)
            XCTAssertNil(again)
        }
    }

    func testAPictureThatIsNoDrawingIsLeftAlone() async throws {
        let vault = try TemporaryVault.make(prefix: "DrawingRecording", for: self)
        let location = try vault.writeFile("Icon.svg", text: "<svg xmlns=\"http://www.w3.org/2000/svg\"/>")
        let rewritten = try await DrawingRecordingService().linkWriting(inDrawingAt: location, to: lecture)
        XCTAssertNil(rewritten)
        XCTAssertEqual(DrawingMetadataReader.inkRecordings(atCoordinatedLocation: location), [])
        XCTAssertEqual(try String(contentsOf: location, encoding: .utf8), "<svg xmlns=\"http://www.w3.org/2000/svg\"/>")
    }

    // MARK: A moved recording

    func testAMovedRecordingsNewAddressIsInTheFile() async throws {
        let newAddress = "obsidian://open?vault=Studies&file=Physics%2FLecture.m4a", oldAddress = lecture.address
        for format in DrawingFormat.allCases {
            let vault = try TemporaryVault.make(prefix: "DrawingRecording", for: self), service = DrawingRecordingService()
            let location = try savedDrawing(format, writtenAt: [5], recordings: [lecture], in: vault)
            let unmoved = try await service.rewriteRecordingAddresses(inDrawingAt: location) { _ in nil }
            XCTAssertNil(unmoved)
            let rewritten = try await service.rewriteRecordingAddresses(inDrawingAt: location) { address in address == oldAddress ? newAddress : nil }
            XCTAssertNotNil(rewritten, "\(format)")
            XCTAssertEqual(try payload(at: location, format).inkRecordings, [InkRecording(address: newAddress, start: Self.start, lengthSeconds: 60)], "\(format)")
        }
    }
}
