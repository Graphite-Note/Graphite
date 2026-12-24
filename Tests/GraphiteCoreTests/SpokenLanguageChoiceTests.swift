/**
 * File: SpokenLanguageChoiceTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The language wanted for a transcript is matched to one the device can transcribe, never to another language.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class SpokenLanguageChoiceTests: XCTestCase {
    private let available = ["de_CH", "de_DE", "en_GB", "en_SG", "en_US", "fr_FR", "pt_BR", "zh_CN", "zh_TW"]

    func testTheSameRegionComesFirstThenTheLanguagesLargest() {
        XCTAssertEqual(SpokenLanguageChoice.closest(to: "de_CH", among: available), "de_CH")
        XCTAssertEqual(SpokenLanguageChoice.closest(to: "de-CH", among: available), "de_CH", "However the identifier is written.")
        XCTAssertEqual(SpokenLanguageChoice.closest(to: "de_AT", among: available), "de_DE")
        XCTAssertEqual(SpokenLanguageChoice.closest(to: "en", among: available), "en_US", "Not Singapore's, the first of the list.")
        XCTAssertEqual(SpokenLanguageChoice.closest(to: "en-CH", among: available), "en_US")
        XCTAssertEqual(SpokenLanguageChoice.closest(to: "fr-CH", among: available), "fr_FR")
        XCTAssertEqual(SpokenLanguageChoice.closest(to: "pt_PT", among: available), "pt_BR")
        XCTAssertEqual(SpokenLanguageChoice.closest(to: "en_AU", among: ["en_GB", "en_SG"]), "en_GB")
    }

    func testAnotherScriptIsNotTheSameLanguage() {
        XCTAssertEqual(SpokenLanguageChoice.closest(to: "zh-Hant-HK", among: available), "zh_TW")
        XCTAssertEqual(SpokenLanguageChoice.closest(to: "zh-Hans", among: available), "zh_CN")
        XCTAssertNil(SpokenLanguageChoice.closest(to: "zh-Hant", among: ["zh_CN"]))
    }

    func testALanguageTheDeviceDoesNotKnowIsNotReplacedByAnother() {
        XCTAssertNil(SpokenLanguageChoice.closest(to: "ar_EG", among: available))
        XCTAssertNil(SpokenLanguageChoice.closest(to: "de_CH", among: []))
    }
}
