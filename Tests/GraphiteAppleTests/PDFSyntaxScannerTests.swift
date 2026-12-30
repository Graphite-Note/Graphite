/**
 * File: PDFSyntaxScannerTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: What the PDF scanner reads for each kind of value, also for numbers and names written in unusual or damaged ways,
 *              and where it stands afterwards.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteApple

final class PDFSyntaxScannerTests: XCTestCase {
    /// Reads the first value of `text` and says how much of the text it took.
    private func read(_ text: String) -> (value: PDFSyntaxValue?, length: Int) {
        Data(text.utf8).withUnsafeBytes { bytes in
            var scanner = PDFSyntaxScanner(bytes: bytes)
            let value = scanner.readValue()
            return (value, scanner.position)
        }
    }

    private func check(_ expectations: [(text: String, value: PDFSyntaxValue?, length: Int)], line: UInt = #line) {
        for (text, value, length) in expectations {
            let result = read(text)
            XCTAssertEqual(result.value, value, text.debugDescription, line: line)
            XCTAssertEqual(result.length, length, "The place after \(text.debugDescription)", line: line)
        }
    }

    func testNumbers() {
        check([
            ("12 ", .integer(12), 2), ("-3]", .integer(-3), 2), ("+4", .integer(4), 2), ("007", .integer(7), 3), ("-0", .integer(0), 2),
            ("9223372036854775807", .integer(.max), 19), ("-9223372036854775808", .integer(.min), 20),
            ("9223372036854775808", .otherNumber, 19), ("-9223372036854775809", .otherNumber, 20),
            ("1.5 2", .otherNumber, 3), ("-.5", .otherNumber, 3), ("4.", .otherNumber, 2), ("--1", .otherNumber, 3), ("1-2", .otherNumber, 3)
        ])
        check([("+.", nil, 0), ("-", nil, 0), (".", nil, 0), ("12a", nil, 0), ("1e5", nil, 0), ("R", nil, 0), ("obj", nil, 0)])
    }

    func testAReferenceIsTwoUnsignedIntegersAndR() {
        check([
            ("12 0 R", .reference(12), 6), ("12 0 R/Next", .reference(12), 6), ("12\n0 %comment\nR ", .reference(12), 15), ("12 0R", .reference(12), 5),
            ("12 0 RG", .integer(12), 2), ("12 0 obj", .integer(12), 2), ("12 0", .integer(12), 2), ("12 1.5 R", .integer(12), 2),
            ("12 R", .integer(12), 2), ("+12 0 R", .integer(12), 3), ("-12 0 R", .integer(-12), 3), ("12", .integer(12), 2)
        ])
    }

    func testKeywordsAndNames() {
        check([
            ("true", .boolean(true), 4), ("false>>", .boolean(false), 5), ("null", .null, 4), ("truly", nil, 0),
            ("/Name/Next", .name("Name"), 5), ("/A#42C ", .name("ABC"), 6), ("/A#4", .name("A#4"), 4), ("/A#zz1", .name("A#zz1"), 6),
            ("/ 1", .name(""), 1), ("/Zo\u{EB}[", .name("Zo\u{EB}"), 5)
        ])
    }

    func testAnArrayOfAStrokesPointsHoldsEachNumber() {
        check([("[ [1 2.5 -3 4 0 R] /N (a) ]", .array([.array([.integer(1), .otherNumber, .integer(-3), .reference(4)]), .name("N"), .string(Data("a".utf8))]), 27)])
    }

    /// The later of two entries of one key counts, and the earlier one stays under a key no file has, with its own ranges.
    func testADictionaryKeepsWhereItsEntriesAre() throws {
        guard case .dictionary(let dictionary)? = read("<< /A 1 /B (x) /A 22 >>").value else { return XCTFail("No dictionary was read.") }
        XCTAssertEqual(dictionary.entries["A"], .integer(22))
        XCTAssertEqual(dictionary.sourceRanges["A"], 18..<20)
        XCTAssertEqual(dictionary.entryRanges["A"], 15..<20)
        XCTAssertEqual(dictionary.entries["B"], .string(Data("x".utf8)))
        XCTAssertEqual(dictionary.sourceRanges["B"], 11..<14)
        let earlierKey = try XCTUnwrap(dictionary.entries.keys.first { key in key != "A" && key != "B" })
        XCTAssertEqual(dictionary.entries[earlierKey], .integer(1))
        XCTAssertEqual(dictionary.sourceRanges[earlierKey], 6..<7)
        XCTAssertEqual(dictionary.entryRanges[earlierKey], 3..<7)
    }

    func testEachByteIsWhitespaceADelimiterOrRegular() {
        for byte in UInt8.min...UInt8.max {
            let isWhitespace = [0x00, 0x09, 0x0A, 0x0C, 0x0D, 0x20].contains(byte)
            XCTAssertEqual(PDFSyntaxScanner.isWhitespace(byte), isWhitespace, "Byte \(byte)")
            XCTAssertEqual(PDFSyntaxScanner.isRegular(byte), !isWhitespace && !Data("()<>[]{}/%".utf8).contains(byte), "Byte \(byte)")
        }
    }
}
