/**
 * File: NoteViewModeControlTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The three-way view control of every platform: its three choices, their order and names, its size on
 *              the Mac and elsewhere, the pill that moves at touch-down before the note's view changes, and the three
 *              symbols' ink lined up in their segments, and on the Mac the room at its ends inside the toolbar's glass.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 10/12/2026
 */

import XCTest
import SwiftUI
@testable import GraphiteUI

final class NoteViewModeControlTests: XCTestCase {
    func testSegmentsAreReadingLivePreviewAndSourceInObsidiansOrder() {
        XCTAssertEqual(NoteViewModeSegment.all.map(\.mode), [.reading, .livePreview, .source])
    }

    func testSegmentsUseTheBookThePageWithAPenAndTheCodeSymbol() {
        XCTAssertEqual(NoteViewModeSegment.all.map(\.symbolName), ["book", "long.text.page.and.pencil", "chevron.left.forwardslash.chevron.right"])
    }

    func testSegmentsAreNamedForVoiceOver() {
        XCTAssertEqual(NoteViewModeSegment.all.map(\.title), ["Reading", "Live Preview", "Source"])
    }

    func testEveryViewModeHasItsOwnSegment() {
        for mode in NoteViewMode.allCases {
            XCTAssertEqual(NoteViewModeSegment.segment(for: mode).mode, mode)
        }
        XCTAssertEqual(Set(NoteViewModeSegment.all.map(\.id)).count, NoteViewMode.allCases.count)
    }

    func testEachSegmentIsAtLeastAFingerTipWideOrAMacToolbarButtonHigh() {
        #if os(macOS)
        XCTAssertGreaterThanOrEqual(NoteViewModeControl.segmentSize, 28, "The Mac's toolbar buttons are 28 points high.")
        XCTAssertLessThan(NoteViewModeControl.segmentSize, 44, "No touch-sized targets in the Mac's toolbar.")
        #else
        XCTAssertGreaterThanOrEqual(NoteViewModeControl.segmentSize, 44)
        #endif
    }

    #if os(macOS)
    /// Reported 2026-12-10 with a picture of the Mac's toolbar: the pill touched the glass's rounded end, 4.5 points of
    /// glass above and below it and none at the end. The control keeps that much room at each end.
    @MainActor
    func testTheMacControlKeepsThePillsGapAboveAndBelowAtItsEnds() {
        XCTAssertEqual(NoteViewModeControl.endInset, (35 - (NoteViewModeControl.segmentSize - 4)) / 2,
                       "The pill's gap in the 35-point glass, the same at the ends as above and below")
        let control = NSHostingView(rootView: NoteViewModeControl(mode: .reading) { _ in })
        let segments = NoteViewModeControl.segmentSize * CGFloat(NoteViewModeSegment.all.count)
        XCTAssertEqual(control.fittingSize.width, segments + 2 * NoteViewModeControl.endInset, accuracy: 0.5)
        XCTAssertEqual(control.fittingSize.height, NoteViewModeControl.segmentSize, accuracy: 0.5, "No room added above or below")
    }
    #endif

    // MARK: Symbols lined up

    /// Reported 2026-12-10: the page with a pen sat higher than the book and `</>`. Its page stood 1.6 pt above the
    /// book and was taller; the pencil's tip below it hid that from a box around all the ink. Measured in a 44 pt
    /// segment at 16 pt (the iPhone and iPad) and in a 30 pt segment at 13 pt (the Mac).
    @MainActor
    func testThePageIsLevelWithTheBookAndTheBookAndCodeAreCentred() throws {
        for (segmentSize, pointSize) in [(CGFloat(44), CGFloat(16)), (30, 13)] {
            let inks = try NoteViewModeSegment.all.map { segment in
                try Self.ink(of: NoteViewModeSymbol(segment: segment, pointSize: pointSize), in: segmentSize)
            }
            let (book, page, code) = (inks[0].all, inks[1], inks[2].all)
            XCTAssertEqual(book.midY, segmentSize / 2, accuracy: 0.5, "The book at \(pointSize) pt is centred upright")
            XCTAssertEqual(code.midY, book.midY, accuracy: 0.5, "</> at \(pointSize) pt is level with the book")
            XCTAssertEqual(page.leftSide.midY, book.midY, accuracy: 0.5, "The page at \(pointSize) pt is level with the book")
            XCTAssertEqual(page.leftSide.height, book.height, accuracy: 1, "The page at \(pointSize) pt is the book's height")
            XCTAssertEqual(page.all.midX, segmentSize / 2, accuracy: 1.5, "The page and pencil at \(pointSize) pt stay near the middle")
        }
    }

    /// The box of the dark pixels of `symbol` drawn black on white, centred in a square segment, in points, and the box
    /// of those in its leftmost 1.5 points: a page's left side, which runs its whole height.
    @MainActor
    private static func ink(of symbol: some View, in segmentSize: CGFloat) throws -> (all: CGRect, leftSide: CGRect) {
        let scale: CGFloat = 8
        let renderer = ImageRenderer(content: symbol.foregroundStyle(Color.black)
            .frame(width: segmentSize, height: segmentSize).background(Color.white))
        renderer.scale = scale
        let image = try XCTUnwrap(renderer.cgImage)
        let width = image.width, height = image.height
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        func box(columns: Range<Int>) -> CGRect {
            var top = height, bottom = -1, left = width, right = -1
            for row in 0..<height {
                for column in columns where pixels[(row * width + column) * 4] < 128 {
                    top = min(top, row)
                    bottom = max(bottom, row)
                    left = min(left, column)
                    right = max(right, column)
                }
            }
            return CGRect(x: CGFloat(left) / scale, y: CGFloat(top) / scale,
                          width: CGFloat(right + 1 - left) / scale, height: CGFloat(bottom + 1 - top) / scale)
        }
        let all = box(columns: 0..<width)
        XCTAssertGreaterThan(all.height, 0, "The symbol draws")
        let leftColumn = Int(all.minX * scale)
        return (all, box(columns: leftColumn..<min(width, leftColumn + Int(1.5 * scale))))
    }

    // MARK: Touch-down

    func testThePillMovesAtTouchDownBeforeTheNotesViewChanges() {
        var touch = NoteViewModeControlTouch()
        touch.pressChanged(on: .source, isPressed: true)
        XCTAssertEqual(touch.displayedMode(currentMode: .reading), .source, "The pill marks the segment under the finger at once.")
        touch.choose(.source)
        touch.pressChanged(on: .source, isPressed: false)
        XCTAssertEqual(touch.displayedMode(currentMode: .reading), .source, "Lifted, the pill stays while the note switches.")
        touch.noteViewModeChanged()
        XCTAssertEqual(touch.displayedMode(currentMode: .source), .source)
    }

    func testAFingerSlidingOffASegmentTakesThePillBack() {
        var touch = NoteViewModeControlTouch()
        touch.pressChanged(on: .livePreview, isPressed: true)
        touch.pressChanged(on: .livePreview, isPressed: false)
        XCTAssertEqual(touch.displayedMode(currentMode: .reading), .reading)
        XCTAssertEqual(touch, NoteViewModeControlTouch(), "Nothing is left pending.")
    }

    func testTheLiftOfAnotherSegmentDoesNotTakeThePillFromTheOneUnderTheFinger() {
        var touch = NoteViewModeControlTouch()
        touch.pressChanged(on: .source, isPressed: true)
        touch.pressChanged(on: .livePreview, isPressed: false)
        XCTAssertEqual(touch.displayedMode(currentMode: .reading), .source)
    }

    func testAViewChangedAnotherWayWhileAChoiceWaitsIsWhatThePillShows() {
        var touch = NoteViewModeControlTouch()
        touch.choose(.source)
        touch.noteViewModeChanged()
        XCTAssertEqual(touch.displayedMode(currentMode: .livePreview), .livePreview)
    }
}
