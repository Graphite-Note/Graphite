/**
 * File: LivePreviewBlockDropPlaceTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: What is dropped on a block Live Preview draws goes after it, or before it at its start, never into its
 *              hidden source; the properties and the text around keep their place (HUNT-559, HUNT-521).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class LivePreviewBlockDropPlaceTests: XCTestCase {
    func testADropAnywhereInADrawnBlockGoesBesideIt() {
        let table = "| a | b |\r\n| --- | --- |\r\n| 1 | 2 |"
        let source = "---\r\ntag: x\r\n---\r\nText\r\n\r\n\(table)\r\n\r\nAfter\r\n" as NSString
        let scannedBlocks = LivePreviewBlockScanner.blocks(in: source)
        let blocks = zip(scannedBlocks, LivePreviewBlockKey.keys(for: scannedBlocks)).map { block, key in
            LivePreviewBlockEntry(block: block, range: block.range, key: key)
        }
        let tableRange = source.range(of: table)
        let place = { (index: Int) in LivePreviewBlockDropPlace.place(forDropAt: index, amongDrawnBlocks: blocks, in: source) }
        XCTAssertEqual(place(tableRange.location), tableRange.location, "Before it at its start.")
        for index in (tableRange.location + 1)..<NSMaxRange(tableRange) { XCTAssertEqual(place(index), NSMaxRange(tableRange), "\(index)") }
        XCTAssertNil(place(source.range(of: "Text").location))
        XCTAssertNil(place(source.range(of: "After").location))
        XCTAssertNil(place(source.range(of: "tag").location), "The properties are no block to drop beside.")
    }
}
