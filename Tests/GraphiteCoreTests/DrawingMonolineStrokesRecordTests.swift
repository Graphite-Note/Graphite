/**
 * File: DrawingMonolineStrokesRecordTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: A drawing's editing record keeps which strokes are monoline, one bit per stroke, beside PencilKit's
 *              archive; records without such strokes are written as before and read by older builds as before.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */
import XCTest
import GraphiteCore

final class DrawingMonolineStrokesRecordTests: XCTestCase {
    private let strokes = Data(repeating: 7, count: 64)

    func testTheBitmapKeepsEveryStrokeIndexInOneBitEach() {
        let strokeIndexes = IndexSet([0, 3, 7, 8, 21])
        let bitmap = StrokeIndexBitmap.bitmap(of: strokeIndexes)
        XCTAssertEqual(Array(bitmap), [0b1000_1001, 0b0000_0001, 0b0010_0000], "Bit index % 8 of byte index / 8, no byte past the highest index.")
        XCTAssertEqual(StrokeIndexBitmap.strokeIndexes(in: bitmap), strokeIndexes)
        XCTAssertTrue(StrokeIndexBitmap.bitmap(of: []).isEmpty)
        XCTAssertEqual(StrokeIndexBitmap.strokeIndexes(in: Data([0, 0])), [])
    }

    func testTheMonolineStrokesAreReadBackFromTheRecordWithoutRaisingItsVersion() throws {
        let payload = DrawingPayload(width: 400, height: 200, background: .white, strokes: strokes, monolineStrokeIndexes: [1, 9])
        XCTAssertEqual(payload.version, 1, "A build that does not know the field reads the strokes as pen ink and loses nothing visible.")
        let reread = try XCTUnwrap(DrawingPayload.decodeIfValid(payload.encoded()))
        XCTAssertEqual(reread.monolineStrokeIndexes, [1, 9])
        XCTAssertEqual(reread, payload)
        XCTAssertEqual(reread.replacingVisibleContentDigest(Data([1, 2])).monolineStrokeIndexes, [1, 9], "Saving with the file's digest keeps them.")
    }

    func testARecordWithoutMonolineStrokesIsWrittenAsBeforeAndAnOlderRecordHasNone() throws {
        let payload = DrawingPayload(width: 400, height: 200, background: .white, strokes: strokes)
        let record = try XCTUnwrap(PropertyListSerialization.propertyList(from: payload.encoded(), format: nil) as? [String: Any])
        XCTAssertNil(record["monolineStrokes"])
        XCTAssertEqual(try XCTUnwrap(DrawingPayload.decodeIfValid(payload.encoded())).monolineStrokeIndexes, [])

        let withMonoline = DrawingPayload(width: 400, height: 200, background: .white, strokes: strokes, monolineStrokeIndexes: [0])
        let monolineRecord = try XCTUnwrap(PropertyListSerialization.propertyList(from: withMonoline.encoded(), format: nil) as? [String: Any])
        XCTAssertEqual(monolineRecord["monolineStrokes"] as? Data, Data([1]))
    }

    func testABitmapLongerThanTheArchiveIsNotThisArchivesAndTheRecordIsRefused() {
        let payload = DrawingPayload(width: 400, height: 200, background: .white, strokes: Data(count: 2), monolineStrokeIndexes: [100])
        XCTAssertFalse(payload.hasValidGeometry)
        XCTAssertThrowsError(try payload.encoded())
    }
}
