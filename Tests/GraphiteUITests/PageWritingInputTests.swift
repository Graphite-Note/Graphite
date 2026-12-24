/**
 * File: PageWritingInputTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: What writes on a page on each device: the Pencil's settings, a finger's strokes, and how a PDF opens.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteUI

final class PageWritingInputTests: XCTestCase {
    private let pad = PageWritingInput(device: .pad, isPhoneWithPencil: false, drawsOnlyWithPencil: false)
    private let mac = PageWritingInput(device: .mac, isPhoneWithPencil: false, drawsOnlyWithPencil: false)
    private let phone = PageWritingInput(device: .phone, isPhoneWithPencil: false, drawsOnlyWithPencil: false)
    private let duo = PageWritingInput(device: .phone, isPhoneWithPencil: true, drawsOnlyWithPencil: false)
    private let duoWithPencilOnly = PageWritingInput(device: .phone, isPhoneWithPencil: true, drawsOnlyWithPencil: true)

    func testThePencilsSettingsAreTheIPadsAndTheDuos() {
        XCTAssertTrue(pad.takesApplePencil)
        XCTAssertTrue(duo.takesApplePencil, "Apple Pencil (USB-C) writes on both displays of iPhone Duo (#543).")
        XCTAssertFalse(phone.takesApplePencil, "Palm Rejection, Hold to Make a Shape and Pencil Tools do nothing on a phone.")
        XCTAssertFalse(mac.takesApplePencil)
    }

    func testOnlyTheIPadsPencilsAreDoubleTappedOrSqueezed() {
        XCTAssertTrue(pad.takesPencilGestures)
        for input in [duo, duoWithPencilOnly, phone, mac] { XCTAssertFalse(input.takesPencilGestures) }
    }

    /// A finger stroke on a new drawing scrolled the iPhone's page and drew nothing: Draw with Finger was off on every
    /// device, and an iPhone has no Pencil (second persona review, 2026-12-11).
    func testAFingerDrawsByDefaultOnAPhone() {
        XCTAssertTrue(phone.drawsWithFingerByDefault)
        XCTAssertFalse(pad.drawsWithFingerByDefault)
        XCTAssertFalse(mac.drawsWithFingerByDefault)
    }

    func testAFingerStopsDrawingOnTheDuoOnceOnlyThePencilDraws() {
        XCTAssertTrue(duo.drawsWithFingerByDefault, "The Duo's Pencil is sold apart.")
        XCTAssertFalse(duoWithPencilOnly.drawsWithFingerByDefault)
    }

    /// The preference belongs to a device a Pencil writes on.
    func testAnotherIPhoneIgnoresOnlyDrawWithApplePencil() {
        XCTAssertTrue(PageWritingInput(device: .phone, isPhoneWithPencil: false, drawsOnlyWithPencil: true).drawsWithFingerByDefault)
    }

    /// A PDF opened on the iPhone was ready to write on, and the phone's finger draws while writing, so the first swipe drew
    /// a stroke instead of scrolling (reported 2026-12-14). The iPad and the Mac, Pencil-first, still open one to write.
    func testAPDFOpensToReadWhereAFingerDraws() {
        XCTAssertFalse(phone.opensPDFsWriting)
        XCTAssertFalse(duo.opensPDFsWriting)
        XCTAssertTrue(duoWithPencilOnly.opensPDFsWriting)
        XCTAssertTrue(pad.opensPDFsWriting)
        XCTAssertTrue(mac.opensPDFsWriting)
    }
}
