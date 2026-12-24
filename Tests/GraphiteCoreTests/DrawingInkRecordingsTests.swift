/**
 * File: DrawingInkRecordingsTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The recordings a drawing's editing data names: one value beside the strokes, absent without a recording, which earlier builds pass over.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteCore

final class DrawingInkRecordingsTests: XCTestCase {
    private static let start = 700_000_000.0
    private let strokes = Data(repeating: 7, count: 64)

    private func address(_ name: String) -> String { "obsidian://open?vault=Studies&file=\(name).m4a" }

    private func recording(_ name: String, start: Double = start, lengthSeconds: Double = 60) -> InkRecording {
        InkRecording(address: address(name), start: start, lengthSeconds: lengthSeconds)
    }

    private func payload(_ recordings: [InkRecording]) -> DrawingPayload {
        DrawingPayload(width: 400, height: 200, background: .white, strokes: strokes, inkRecordings: recordings)
    }

    // MARK: In the drawing's editing data

    func testTheRecordingsAndTheirPausesAreReadBack() throws {
        let paused = try XCTUnwrap(InkRecording(address: address("Paused"), spans: [
            InkRecordingSpan(start: Self.start, fileSeconds: 0, lengthSeconds: 10), InkRecordingSpan(start: Self.start + 300, fileSeconds: 10, lengthSeconds: 20)
        ]))
        let written = payload([paused, recording("Later", start: Self.start + 1_000)])
        XCTAssertEqual(written.version, payload([]).version, "An earlier Graphite opens it, and knows nothing of the recordings.")
        let reread = try XCTUnwrap(DrawingPayload.decodeIfValid(written.encoded()))
        XCTAssertEqual(reread.inkRecordings, written.inkRecordings)
        XCTAssertEqual(reread.inkRecordings.first?.seconds(ofWritingAt: Self.start + 305), 15)
        XCTAssertEqual(reread.replacingVisibleContentDigest(Data([1, 2])).inkRecordings, written.inkRecordings, "Saving with the file's digest keeps them.")
    }

    func testADrawingWithoutARecordingIsWrittenByteForByteAsBefore() throws {
        let plain = DrawingPayload(width: 400, height: 200, background: .white, strokes: strokes)
        let record = try XCTUnwrap(PropertyListSerialization.propertyList(from: plain.encoded(), format: nil) as? [String: Any])
        XCTAssertNil(record[DrawingPayload.inkRecordingFieldName])
        XCTAssertEqual(try payload([]).encoded(), try plain.encoded())
        XCTAssertEqual(try payload([recording("Lecture")]).replacingInkRecordings([]).encoded(), try plain.encoded())
    }

    /// An earlier Graphite counts the objects of a property list and refuses one with more than a drawing had then.
    func testManyRecordingsAreOneObjectOfTheRecord() throws {
        let recordings = (0..<40).map { index in recording("Lecture \(index)", start: Self.start + Double(index) * 100) }
        let addedObjectCount = try objectCount(of: payload(recordings).encoded()) - objectCount(of: payload([]).encoded())
        XCTAssertEqual(addedObjectCount, 2, "The field's name and its one value.")
    }

    /// The number of objects a binary property list says it has, in the 32 bytes at its end.
    private func objectCount(of propertyList: Data) throws -> Int {
        XCTAssertTrue(propertyList.starts(with: Data("bplist00".utf8)))
        return propertyList.suffix(24).prefix(8).reduce(0) { count, byte in count << 8 | Int(byte) }
    }

    /// What a Graphite from before the field reads of a drawing: the fields it knows, whatever else there is.
    func testADecoderThatDoesNotKnowTheFieldReadsTheRest() throws {
        struct EarlierPayload: Decodable {
            let version: Int
            let width: Double
            let strokes: Data
        }
        let earlier = try PropertyListDecoder().decode(EarlierPayload.self, from: payload([recording("Lecture")]).encoded())
        XCTAssertEqual(earlier.width, 400)
        XCTAssertEqual(earlier.strokes, strokes)
    }

    func testADamagedRecordCostsTheDrawingNothingElse() throws {
        var record = try XCTUnwrap(PropertyListSerialization.propertyList(from: payload([recording("Lecture")]).encoded(), format: nil) as? [String: Any])
        record[DrawingPayload.inkRecordingFieldName] = Data("not a list".utf8)
        let damaged = try PropertyListSerialization.data(fromPropertyList: record, format: .binary, options: 0)
        let reread = try XCTUnwrap(DrawingPayload.decodeIfValid(damaged))
        XCTAssertEqual(reread.inkRecordings, [])
        XCTAssertEqual(reread.strokes, strokes)
    }

    func testTheRecordIsBoundedAndTheEarliestRecordingsGoFirst() throws {
        let recordings = (0..<100).map { index in recording("Lecture \(index)", start: Self.start + Double(index) * 100) }
        let kept = DrawingInkRecordings.recordings(in: try XCTUnwrap(DrawingInkRecordings.encoded(recordings)))
        XCTAssertEqual(kept, Array(recordings.suffix(DrawingInkRecordings.maximumRecordingCount)))
        XCTAssertNil(DrawingInkRecordings.encoded([]))
    }

    // MARK: Which recordings

    func testOnlyRecordingsAStrokeWasWrittenDuringAreNamed() {
        let first = recording("First"), second = recording("Second", start: Self.start + 100)
        XCTAssertEqual(DrawingInkRecordings.named(among: [first, second], byStrokesWrittenAt: [Self.start - 5, Self.start + 130]), [second])
        XCTAssertEqual(DrawingInkRecordings.named(among: [first, second], byStrokesWrittenAt: []), [])
    }

    func testARecordingIsAddedInItsPlaceAndReplacesTheOneOfItsAddress() {
        let early = recording("Early"), late = recording("Late", start: Self.start + 100), longer = recording("Early", lengthSeconds: 90)
        XCTAssertEqual(DrawingInkRecordings.adding(early, to: [late]), [early, late])
        XCTAssertEqual(DrawingInkRecordings.adding(longer, to: [early, late]), [longer, late])
    }

    func testAMovedRecordingsAddressFollowsAndTheOthersStay() {
        let moved = recording("Lecture"), other = recording("Other", start: Self.start + 100)
        let newAddress = address("Week 3")
        let rewritten = DrawingInkRecordings.rewritingAddresses(of: [moved, other]) { [moved] address in address == moved.address ? newAddress : nil }
        XCTAssertEqual(rewritten, [recording("Week 3"), other])
        XCTAssertNil(DrawingInkRecordings.rewritingAddresses(of: [moved, other]) { _ in nil })
    }

    func testTheIndexReadsALinkForEachRecording() {
        XCTAssertEqual(DrawingInkRecordings.indexedText(of: []), "")
        XCTAssertTrue(DrawingInkRecordings.indexedText(of: [recording("Lecture")]).contains("Lecture.m4a"))
    }
}
