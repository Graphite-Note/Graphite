/**
 * File: PropertyLinkedTextTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Links in a property's text: which values draw links, how each link reads, and the address each drawn link
 *              carries back to the link it opens.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 14/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

final class PropertyLinkedTextTests: XCTestCase {
    /// Asked for 2026-12-14: a web address, a Markdown link or a link inside other words in a property was plain text.
    func testAddressesMarkdownLinksAndLinksInsideTextAreLinksButPlainWordsAreNot() {
        XCTAssertTrue(PropertyTextLinks.containsLink("https://www.apple.com"))
        XCTAssertTrue(PropertyTextLinks.containsLink("[Apple](https://www.apple.com)"))
        XCTAssertTrue(PropertyTextLinks.containsLink("See [[Welcome]] and https://example.com"))
        XCTAssertTrue(PropertyTextLinks.containsLink("www.example.com"))
        XCTAssertFalse(PropertyTextLinks.containsLink("A plain value [with brackets]"))
        XCTAssertFalse(PropertyTextLinks.containsLink("![[Diagram.png]]"), "An embed is not a link to open.")
    }

    /// Seen on the iPhone 2026-12-14: in the reading view a property holding a web address was plain text, as the
    /// read-only row drew any text but a lone `[[link]]` as text.
    func testTheReadingViewDrawsEveryKindOfLinkAsLinksAndPlainTextAsText() {
        XCTAssertNil(PropertyRow.readOnlyText(of: .text("https://www.vvz.ethz.ch/Vorlesungsverzeichnis/lerneinheit.view?lang=en")))
        XCTAssertNil(PropertyRow.readOnlyText(of: .text("[Slides](https://www.example.com/slides)")))
        XCTAssertNil(PropertyRow.readOnlyText(of: .text("See [[Signals]] and https://example.org")))
        XCTAssertEqual(PropertyRow.readOnlyText(of: .text("Spec: C&N, Comm, E&P")), "Spec: C&N, Comm, E&P")
    }

    func testEachLinkReadsAsItsWordsOrNameAndTheTextAroundStaysAsWritten() {
        let links = PropertyTextLinks("See [[Welcome|the start]], [[Welcome]], [Apple](https://www.apple.com) and https://example.com")
        XCTAssertEqual(links.links.map(\.label), ["the start", "Welcome", "Apple", "https://example.com"])
        XCTAssertEqual(String(links.attributed.characters), "See the start, Welcome, Apple and https://example.com")
        XCTAssertEqual(PropertyTextLinks.label(of: "[](https://example.com)"), "https://example.com", "A link without words reads as its address.")
    }

    func testEachDrawnLinkCarriesTheIndexOfTheLinkItOpens() throws {
        let links = PropertyTextLinks("[[A]] and [B](https://b.example)")
        let addresses = links.attributed.runs.compactMap(\.link)
        XCTAssertEqual(addresses.map { address in PropertyLinkOpening.linkIndex(of: address) }, [0, 1])
        XCTAssertNil(PropertyLinkOpening.linkIndex(of: try XCTUnwrap(URL(string: "https://b.example"))), "A web address is not one of the drawn links.")
    }

    /// HUNT-574: `[[A]], [[B]]` starts and ends with link brackets, and was drawn as one link to a note `A]], [[B`.
    @MainActor
    func testTwoLinksInOneValueAreNotTakenForOne() {
        XCTAssertNil(PropertyItems.linkTarget(in: "[[Anna]], [[Ben]]"))
        XCTAssertEqual(PropertyTextLinks("[[Anna]], [[Ben]]").links.map(\.label), ["Anna", "Ben"])
        XCTAssertEqual(PropertyItems.linkTarget(in: "[[Anna|A]]"), "Anna")
    }
}
