/**
 * File: SVGUnreadableValueTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: SVG files with a value or an element SwiftDraw does not understand are drawn without it (HUNT-1229), as a
 *              browser draws them, and what is left of the file stays byte for byte.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
import CoreGraphics
import XCTest
@testable import GraphiteApple

final class SVGUnreadableValueTests: XCTestCase {
    private static let sideLength = 100

    /// Each of these left the whole file without a picture.
    func testAValueNotUnderstoodCostsNotThePicture() throws {
        let values = [
            #"stroke-linejoin="square""#, #"mask="none""#, #"clip-path="none""#, #"filter="none""#, #"stroke="inherit""#, #"transform="none""#,
            #"opacity="auto""#, #"rx="auto""#, #"style="mix-blend-mode:normal;stroke-linejoin:arcs""#,
        ]
        for value in values {
            let image = try draw(##"<rect x="50" width="50" height="100" fill="#0000ff" \##(value)/>"##)
            XCTAssertEqual(try color(of: image, column: 75, row: 50), [0, 0, 255, 255], value)
            XCTAssertEqual(try color(of: image, column: 25, row: 50)[3], 0, value)
        }
    }

    func testAnInheritedColorIsTheOneAround() throws {
        let image = try draw(##"<g fill="#00ff00"><rect width="50" height="100" fill="inherit"/><rect x="50" width="50" height="100" style="fill:inherit;stroke:none"/></g>"##)
        XCTAssertEqual(try color(of: image, column: 25, row: 50), [0, 255, 0, 255])
        XCTAssertEqual(try color(of: image, column: 75, row: 50), [0, 255, 0, 255])
    }

    /// Without its size a rectangle, and without its data a path, draws nothing, also with a title inside; the shapes around it do.
    func testAnElementThatCannotBeDrawnLeavesTheOthers() throws {
        let image = try draw(##"<rect/><path d="none"><title>A title</title></path><g><rect width="100" height="100" fill="#ff0000"/></g>"##)
        XCTAssertEqual(try color(of: image, column: 50, row: 50), [255, 0, 0, 255])
    }

    /// An inner drawing without a size, or with one in percent, is as large as the outer one, or that part of it, at its own place.
    func testADrawingInsideTheDrawingKeepsItsPlace() throws {
        for size in ["", #"width="50%" height="100%""#] {
            let image = try draw(##"<svg x="50" \##(size)><rect width="20" height="100" fill="#ff0000"/></svg>"##)
            XCTAssertEqual(try color(of: image, column: 60, row: 50), [255, 0, 0, 255], size)
            XCTAssertEqual(try color(of: image, column: 10, row: 50)[3], 0, size)
        }
    }

    /// The semicolon that ends an entity ends no declaration of a style, and a comment is no element.
    func testEntitiesAndCommentsAreKept() throws {
        let file = ##"<!DOCTYPE svg [<!ENTITY blue "#0000ff">]><svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"><!-- <rect> -->"##
            + #"<rect width="100" height="100" mask="none" style="fill:&blue;;stroke:none"/></svg>"#
        XCTAssertEqual(try color(of: image(of: file), column: 50, row: 50), [0, 0, 255, 255])
    }

    func testOnlyTheTagsWithSuchAValueAreWrittenAgain() throws {
        let kept = "<g  id='a' ><path d=\"M0 0h9\"\n/> text &amp; more </g>"
        let file = Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"9\" height=\"9\">\(kept)<rect width=\"9\" height=\"9\" mask=\"none\"/></svg>".utf8)
        var removal = SVGUnreadableValueRemoval { data in !String(decoding: data, as: UTF8.self).contains("mask") }
        let readable = try XCTUnwrap(removal.readableFile(from: file))
        XCTAssertEqual(String(decoding: readable, as: UTF8.self),
                       "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"9\" height=\"9\">\(kept)<rect width=\"9\" height=\"9\"/></svg>")
    }

    /// A reader that reads nothing ends the search instead of keeping it going.
    func testAFileNothingCanBeReadOfIsGivenUp() throws {
        let shapes = (0..<3_000).map { number in "<rect x=\"\(number)\" width=\"1\" height=\"1\"/>" }.joined()
        var readingCount = 0
        var removal = SVGUnreadableValueRemoval { _ in
            readingCount += 1
            return false
        }
        XCTAssertNil(try removal.readableFile(from: Data("<svg xmlns=\"http://www.w3.org/2000/svg\">\(shapes)</svg>".utf8)))
        XCTAssertLessThanOrEqual(readingCount, 2_000)
    }

    // MARK: Helpers

    private func draw(_ content: String) throws -> CGImage {
        try image(of: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"100\">\(content)</svg>")
    }

    private func image(of file: String) throws -> CGImage {
        try SVGImageRenderer.image(fromFileData: Data(file.utf8), limit: PreviewPixelLimit(maximumPixelDimension: Self.sideLength))
    }

    /// Red, green, blue and opacity of one pixel, counted from the top left.
    private func color(of image: CGImage, column: Int, row: Int) throws -> [Int] {
        var pixel = [UInt8](repeating: 0, count: 4)
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        try pixel.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: colorSpace,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: -column, y: row + 1 - image.height, width: image.width, height: image.height))
        }
        return pixel.map(Int.init)
    }
}
