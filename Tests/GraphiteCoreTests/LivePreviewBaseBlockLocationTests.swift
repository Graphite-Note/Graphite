/**
 * File: LivePreviewBaseBlockLocationTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: Where a note's ```base block is, found by the YAML it holds.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
@testable import GraphiteCore

final class LivePreviewBaseBlockLocationTests: XCTestCase {
    private let yaml = "views:\n  - type: table\n    name: Table"

    func testFindsTheBlockFromItsOpeningFenceToTheEndOfItsClosingLine() throws {
        let text = "Intro\n\n```base\n\(yaml)\n```\nAfter\n"
        let range = try XCTUnwrap(LivePreviewBlockScanner.firstBaseBlock(yaml: yaml, in: text))
        XCTAssertEqual((text as NSString).substring(with: range), "```base\n\(yaml)\n```\n")
    }

    func testAnotherBlockOrAFencedBlockOfAnotherLanguageIsNotIt() {
        let text = "```base\nviews:\n  - type: list\n    name: List\n```\n```swift\n\(yaml)\n```\n"
        XCTAssertNil(LivePreviewBlockScanner.firstBaseBlock(yaml: yaml, in: text))
    }

    func testTheFirstOfTwoIdenticalBlocksIsFound() throws {
        let text = "```base\n\(yaml)\n```\ntext\n```base\n\(yaml)\n```\n"
        let range = try XCTUnwrap(LivePreviewBlockScanner.firstBaseBlock(yaml: yaml, in: text))
        XCTAssertEqual(range.location, 0)
    }

    func testTheYAMLMayCarryBlankLinesAroundItWhenAsked() throws {
        let text = "```base\n\(yaml)\n```"
        let range = try XCTUnwrap(LivePreviewBlockScanner.firstBaseBlock(yaml: "\(yaml)\n", in: text))
        XCTAssertEqual(range, NSRange(location: 0, length: (text as NSString).length))
    }
}
