/**
 * File: PictureDataDecodingTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Tells an SVG read off the web from other pictures and pages, whatever is written before its first element.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteApple

final class PictureDataDecodingTests: XCTestCase {
    private let drawing = #"<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><rect width="8" height="8" fill="red"/></svg>"#

    /// Only the first 1,024 bytes were looked at: such an icon showed as a picture that cannot be read.
    func testAnSVGWithALongStartIsAnSVG() {
        let entities = (0..<40).map { number in "<!ENTITY space\(number) \"http://ns.example.com/\(number)/\">" }.joined(separator: "\n")
        let starts = ["", "\u{FEFF}\n", "<?xml version=\"1.0\"?>\n", "<!-- " + String(repeating: "made by a program <g> ", count: 100) + "-->\n",
                      "<?xml version=\"1.0\"?>\n<!DOCTYPE svg PUBLIC \"-//W3C//DTD SVG 1.1//EN\" \"svg11.dtd\" [\n\(entities)\n]>\n"]
        for start in starts {
            let file = Data((start + drawing).utf8)
            XCTAssertTrue(PictureDataDecoding.isSVG(file), String(start.prefix(40)))
            XCTAssertEqual(try PictureDataDecoding.image(from: file, maximumPixelDimension: 64).height, 64, String(start.prefix(40)))
        }
    }

    func testAPageAndAPictureAreNoSVG() {
        XCTAssertFalse(PictureDataDecoding.isSVG(Data("<!DOCTYPE html><html><body>\(drawing)</body></html>".utf8)))
        XCTAssertFalse(PictureDataDecoding.isSVG(Data([0x89, 0x50, 0x4E, 0x47]) + Data(drawing.utf8)))
        XCTAssertFalse(PictureDataDecoding.isSVG(Data("<!-- never closed \(drawing)".utf8)))
        XCTAssertFalse(PictureDataDecoding.isSVG(Data()))
    }
}
