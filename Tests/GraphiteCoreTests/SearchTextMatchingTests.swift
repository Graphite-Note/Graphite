/**
 * File: SearchTextMatchingTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A name is found by the text typed in a search field, whatever the capitals and accents, on a Mac in
 *              Turkish as on one in English.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class SearchTextMatchingTests: XCTestCase {
    func testLatinNamesAreFoundWhateverTheSystemLanguage() {
        for identifier in ["en_US", "tr_TR", "az_AZ", "de_DE", "ar_EG"] {
            let locale = Locale(identifier: identifier)
            XCTAssertTrue("Inter".containsSearchText("inter", locale: locale), identifier)
            XCTAssertTrue("Insert Table".containsSearchText("INSERT", locale: locale), identifier)
            XCTAssertTrue("ITS Theme".containsSearchText("its", locale: locale), identifier)
            XCTAssertTrue("Études".containsSearchText("etudes", locale: locale), identifier)
            XCTAssertFalse("Inter".containsSearchText("serif", locale: locale), identifier)
        }
    }

    func testTurkishCapitalsAreFoundByTheirOwnSmallLetters() {
        let turkish = Locale(identifier: "tr_TR")
        XCTAssertTrue("Isparta".containsSearchText("ısparta", locale: turkish))
        XCTAssertTrue("İstanbul".containsSearchText("istanbul", locale: turkish))
    }
}
