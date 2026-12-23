/**
 * File: CalloutFoldKeysTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The key a callout is remembered by when it is opened or folded, and that a callout without an entry under it
 *              starts as its marker says.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

/// A callout's expansion is remembered under one key, `type.lowercased() + "|" + the written
/// title trimmed`, which the reading view and Live Preview both build with
/// `CalloutFoldKeys.calloutKey`. Without an entry the callout's `-` or `+` marker decides.
final class CalloutFoldKeysTests: XCTestCase {
    /// The keys of the callouts that hide `fragment` in `text`.
    private func keysHiding(_ fragment: String, in text: String, calloutExpansion: [String: Bool]) -> [String] {
        CalloutFoldKeys.collapsedCalloutKeys(hiding: (text as NSString).range(of: fragment).location, in: text, calloutExpansion: calloutExpansion,
                                             device: .ipad)
    }

    func testKeyIsTheLowercasedTypeAndTheTrimmedWrittenTitle() throws {
        let header = try XCTUnwrap(MarkdownQuoteSyntax.calloutHeader(in: "> [!NOTE]-  Title "))
        XCTAssertEqual(header.type, "note")
        XCTAssertEqual(CalloutFoldKeys.calloutKey(type: header.type, title: header.title), "note|Title")
        XCTAssertEqual(CalloutFoldKeys.calloutKey(type: "WARNING", title: "\t Mixed Case  "), "warning|Mixed Case")
        XCTAssertEqual(CalloutFoldKeys.calloutKey(type: "tip", title: "See [[Plan]] and ==marked=="), "tip|See [[Plan]] and ==marked==")
    }

    func testCalloutWithoutATitleHasTheTypeAsTitleInItsKey() throws {
        let header = try XCTUnwrap(MarkdownQuoteSyntax.calloutHeader(in: "> [!note]-"))
        XCTAssertEqual(CalloutFoldKeys.calloutKey(type: header.type, title: header.title), "note|Note")
    }

    func testReadingViewBlockProducesTheSameKeyAsTheHeaderLine() throws {
        let blocks = NotePreviewDocument.blocks(from: "> [!NOTE]-  Title \n> body\n")
        guard case .callout(let type, let title, let folding, _)? = blocks.first else { return XCTFail("Expected a callout, got \(blocks)") }
        XCTAssertEqual(folding, .collapsed)
        XCTAssertEqual(CalloutFoldKeys.calloutKey(type: type, title: title), "note|Title")
    }

    func testWithoutAnEntryTheMarkerDecidesWhetherTheBodyIsHidden() {
        let text = "> [!NOTE]-  Title \n> body\n\n> [!tip]+ Open\n> advice\n\n> [!quote] Plain\n> words\n"
        XCTAssertEqual(keysHiding("body", in: text, calloutExpansion: [:]), ["note|Title"], "Only the body of the '-' callout is hidden.")
        XCTAssertEqual(keysHiding("advice", in: text, calloutExpansion: [:]), [])
        XCTAssertEqual(keysHiding("words", in: text, calloutExpansion: [:]), [])
    }

    func testAnEntryUnderTheKeyOverridesTheMarker() {
        let text = "> [!NOTE]-  Title \n> body\n\n> [!tip]+ Open\n> advice\n"
        XCTAssertEqual(keysHiding("body", in: text, calloutExpansion: ["note|Title": true]), [], "The person expanded the '-' callout.")
        XCTAssertEqual(keysHiding("advice", in: text, calloutExpansion: ["tip|Open": false]), ["tip|Open"], "The person collapsed the '+' callout.")
    }

    func testAnEntryUnderAnyOtherSpellingOfTheKeyIsNotUsed() {
        let text = "> [!NOTE]-  Title \n> body\n"
        for wrongKey in ["NOTE|Title", "note|Title ", "note|title", "note| Title", "Note|Title"] {
            XCTAssertEqual(keysHiding("body", in: text, calloutExpansion: [wrongKey: true]), ["note|Title"], wrongKey)
        }
    }
}
