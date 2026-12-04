/**
 * File: PictureViewerKindTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Which picture viewer a device shows: the gallery on the phone and the iPad, the fitted zoom on the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import XCTest
@testable import GraphiteUI

final class PictureViewerKindTests: XCTestCase {
    func testTheIPadShowsTheGalleryAsThePhoneDoes() {
        XCTAssertEqual(PictureViewerKind.shown(on: .pad), .gallery)
        XCTAssertEqual(PictureViewerKind.shown(on: .phone), .gallery)
    }

    func testTheMacKeepsTheFittedZoom() {
        XCTAssertEqual(PictureViewerKind.shown(on: .mac), .fittedZoom)
    }
}
