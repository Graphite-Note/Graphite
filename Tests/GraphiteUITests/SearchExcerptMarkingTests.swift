/**
 * File: SearchExcerptMarkingTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A search result's or a backlink's line marks the matched words on every platform, the Mac included,
 *              where the words were left unmarked until 2026-12-12.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI

final class SearchExcerptMarkingTests: XCTestCase {
    func testTheMatchedWordsAreMarkedAndTheRestIsNot() {
        let excerpt = "Every periodic signal has a Fourier series"
        let range = (excerpt as NSString).range(of: "Fourier")
        let match = SearchMatch(excerpt: excerpt, highlightedRanges: [range.location..<(range.location + range.length)], location: 0, length: 7)
        let marked = match.highlightedExcerpt(accent: .blue)

        var markedWords: [String] = []
        for run in marked.runs where Self.hasBackground(run) {
            markedWords.append(String(marked[run.range].characters))
        }
        XCTAssertEqual(markedWords, ["Fourier"], "Only the matched word has the mark.")
        XCTAssertEqual(String(marked.characters), excerpt)
    }

    private static func hasBackground(_ run: AttributedString.Runs.Run) -> Bool {
        #if canImport(UIKit)
        run.uiKit.backgroundColor != nil
        #else
        run.backgroundColor != nil
        #endif
    }
}
