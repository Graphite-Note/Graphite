/**
 * File: ParagraphDrawingOnFirstUseTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: What a paragraph of the editor has to draw besides its text is found when it is first drawn, not when it is made.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import XCTest
@testable import GraphiteUI

@MainActor
final class ParagraphDrawingOnFirstUseTests: XCTestCase {
    /// TextKit makes a fragment for every paragraph above the screen at the first key after a whole note was restyled.
    func testMakingAParagraphsFragmentDoesNotReadItsText() {
        let text = NSAttributedString(string: "> quoted", attributes: [ConcealedReplacement.attributeKey: ConcealedReplacement.quoteBar.rawValue])
        let paragraph = CountingParagraph(attributedString: text)
        paragraph.readCount = 0

        let fragment = ConcealedReplacementLayoutFragment(textElement: paragraph, range: paragraph.elementRange)
        XCTAssertEqual(paragraph.readCount, 0)

        _ = fragment.renderingSurfaceBounds
        XCTAssertGreaterThan(paragraph.readCount, 0, "How far a quote's bars reach is found when it is asked for.")
        paragraph.readCount = 0
        _ = fragment.renderingSurfaceBounds
        XCTAssertEqual(paragraph.readCount, 0, "Found once.")
    }
}

private final class CountingParagraph: NSTextParagraph {
    var readCount = 0

    override var attributedString: NSAttributedString {
        readCount += 1
        return super.attributedString
    }
}
