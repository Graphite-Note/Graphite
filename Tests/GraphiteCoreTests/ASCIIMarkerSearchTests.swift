/**
 * File: ASCIIMarkerSearchTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The fast marker checks agree with Foundation's searches on made-up lines and notes, never miss a marker
 *              across the chunks a long note is read in, and count case-folding letters outside ASCII as a possible marker.
 *              Their speed is measured in an optimized build (Docs/Memory-and-speed-iPhone-todo.md section 1), not here.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

import XCTest
@testable import GraphiteCore

final class ASCIIMarkerSearchTests: XCTestCase {
    private static let colorMarkers = ["~={"] + InlineHTMLStyleTags.tagStarts

    func testLineCheckAgreesWithFoundationOnMadeUpLines() {
        var generator = SeededGenerator(seed: 7)
        let pieces = ["!", "[", "![", "]", "a", " ", "é", "<", "≥", "🙂", "\t", "!!", "[["]
        for _ in 0..<2_000 {
            let line = (0..<Int.random(in: 0...12, using: &generator)).map { _ in pieces.randomElement(using: &generator)! }.joined()
            XCTAssertEqual(ASCIIMarkerSearch.contains("![", inLine: line), line.contains("!["), line)
            XCTAssertEqual(ASCIIMarkerSearch.contains("<", inLine: line), line.contains("<"), line)
            XCTAssertEqual(ASCIIMarkerSearch.contains("![", inLine: line.dropFirst()), line.dropFirst().contains("!["), line)
        }
    }

    func testLineCheckFindsAMarkerFoundationsCharacterSearchSkips() {
        // "[" with a combining acute accent is one Character, so Foundation finds no "![": the gate lets the parser decide.
        let line = "![\u{301}[photo.png]]"
        XCTAssertFalse(line.contains("!["))
        XCTAssertTrue(ASCIIMarkerSearch.contains("![", inLine: line))
    }

    func testNoteCheckAgreesWithOneSearchPerMarker() {
        var generator = SeededGenerator(seed: 11)
        let pieces = ["<", "</", "span", "SPAN", "Font", "p", "P", "div", "~=", "{", "~={", "center", "x", " ", "\n", "<sm", "all"]
        for _ in 0..<3_000 {
            let text = (0..<Int.random(in: 0...10, using: &generator)).map { _ in pieces.randomElement(using: &generator)! }.joined() as NSString
            let expected = Self.colorMarkers.contains { marker in text.range(of: marker, options: .caseInsensitive).location != NSNotFound }
            XCTAssertEqual(ASCIIMarkerSearch.mayContainAnyCaseInsensitively(Self.colorMarkers, in: text), expected, text as String)
        }
    }

    func testNoteCheckFindsAMarkerAcrossEveryChunkBoundary() {
        let filler = String(repeating: "word ", count: 7_000)
        for offset in 0..<8 {
            let text = (String(filler.prefix(16_384 - offset)) + "<SMALL>tiny</small>" + filler) as NSString
            XCTAssertTrue(ASCIIMarkerSearch.mayContainAnyCaseInsensitively(Self.colorMarkers, in: text), "offset \(offset)")
        }
        let withoutMarker = (filler + filler + "< span ~= {") as NSString
        XCTAssertFalse(ASCIIMarkerSearch.mayContainAnyCaseInsensitively(Self.colorMarkers, in: withoutMarker))
        XCTAssertTrue(ASCIIMarkerSearch.mayContainAnyCaseInsensitively(Self.colorMarkers, in: (filler + "~={red}") as NSString))
    }

    func testNoteCheckCountsACaseFoldingLetterOutsideASCIIAsAPossibleMarker() {
        // U+017F LATIN SMALL LETTER LONG S folds to "s": the answer may be yes, never a missed marker.
        let text = "<\u{17F}pan style=\"color: red\">" as NSString
        XCTAssertTrue(ASCIIMarkerSearch.mayContainAnyCaseInsensitively(Self.colorMarkers, in: text))
        XCTAssertFalse(ASCIIMarkerSearch.mayContainAnyCaseInsensitively(Self.colorMarkers, in: "" as NSString))
        XCTAssertFalse(ASCIIMarkerSearch.mayContainAnyCaseInsensitively([], in: "<span>" as NSString))
    }
}

/// A small deterministic generator, so a failing made-up input is the same on every run.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
