/**
 * File: MapNoteIconTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: The icons a note can show on a map: the grouped symbol pairings and their Lucide spellings, where an
 *              icon chosen on a base's map is written and as what text, and the icon a placed note carries.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MapNoteIconTests: XCTestCase {
    // MARK: Pairings

    func testTheGroupsOfferTwoHundredThirtySixSymbolsEachWithUniqueNamesInEverySpelling() {
        let pairings = NoteIconSymbols.pairings
        XCTAssertEqual(pairings.count, 236)
        XCTAssertEqual(NoteIconSymbols.categories.map(\.title), ["Study", "Subjects", "Everyday", "Places", "Food and Drink", "Nature and Weather",
                                                                 "Transport", "Activities", "Health and People", "Animals", "Objects", "Symbols"])
        XCTAssertFalse(NoteIconSymbols.categories.contains { category in category.pairings.isEmpty })
        XCTAssertEqual(Set(pairings.map(\.systemName)).count, pairings.count, "Each SF Symbol is offered once.")
        XCTAssertEqual(Set(pairings.map(\.lucideName)).count, pairings.count, "Each Lucide icon is offered once.")
        XCTAssertEqual(Set(pairings.map(\.lucideIdentifier)).count, pairings.count, "Each Lucide name is spelled once.")
        XCTAssertEqual(Array(pairings.prefix(4).map(\.iconizeName)), ["LiBook", "LiBookOpen", "LiLibrary", "LiGraduationCap"],
                       "The symbols offered before keep their place at the start.")
    }

    func testLucidesOwnSpellingPutsAHyphenBeforeEachWordAndBeforeTrailingDigits() {
        let spellings = ["MapPin": "map-pin", "Gamepad2": "gamepad-2", "Building2": "building-2", "Trash2": "trash-2",
                         "CircleDollarSign": "circle-dollar-sign", "X": "x", "Tv": "tv", "AtSign": "at-sign", "PlugZap": "plug-zap"]
        for (lucideName, identifier) in spellings {
            XCTAssertEqual(NoteIconSymbols.Pairing.lucideIdentifier(ofLucideName: lucideName), identifier, lucideName)
        }
    }

    func testEveryPairingIsFoundFromBothOfItsLucideSpellings() {
        for pairing in NoteIconSymbols.pairings {
            XCTAssertEqual(NoteIconSymbols.systemName(forLucideIdentifier: pairing.lucideIdentifier), pairing.systemName, pairing.lucideIdentifier)
            XCTAssertEqual(NoteIconSymbols.lucideIdentifier(forSystemName: pairing.systemName), pairing.lucideIdentifier)
            XCTAssertEqual(NoteIconSymbols.systemName(forIconizeName: pairing.iconizeName), pairing.systemName)
        }
        XCTAssertEqual(NoteIconSymbols.systemName(forLucideIdentifier: "map-pin"), "mappin")
        XCTAssertNil(NoteIconSymbols.systemName(forLucideIdentifier: "castle"), "A Lucide icon without a twin here names none.")
    }

    // MARK: Where an icon chosen on a base's map goes

    func testAMapViewWithoutAnIconPropertyDrawsAndWritesTheNotesOwnIcon() {
        XCTAssertEqual(BaseMarkerIconTarget(markerIconProperty: nil), .noteProperty(key: "icon"))
        XCTAssertEqual(BaseMarkerIconTarget.drawnProperty(of: BaseMapOptions()), .note("icon"))

        var options = BaseMapOptions()
        options.markerIconProperty = .note("kind")
        XCTAssertEqual(BaseMarkerIconTarget.drawnProperty(of: options), .note("kind"))
        XCTAssertEqual(BaseMarkerIconTarget(markerIconProperty: .note("kind")), .noteProperty(key: "kind"))
        XCTAssertEqual(BaseMarkerIconTarget(markerIconProperty: .formula("Type icon")), .derived(.formula("Type icon")),
                       "Icons from a formula are not set per note.")
        XCTAssertEqual(BaseMarkerIconTarget(markerIconProperty: .file("ext")), .derived(.file("ext")))
    }

    func testTheIconPropertyGetsIconizesNameAndAnyOtherPropertyTheMapsPluginsName() {
        let mapPin = NoteIcon.symbol(systemName: "mappin")
        XCTAssertEqual(BaseMarkerIconTarget.propertyText(for: mapPin, key: "icon"), "LiMapPin")
        XCTAssertEqual(BaseMarkerIconTarget.propertyText(for: mapPin, key: "Icon"), "LiMapPin", "The `icon` property in any capitals.")
        XCTAssertEqual(BaseMarkerIconTarget.propertyText(for: mapPin, key: "kind"), "map-pin")
        XCTAssertEqual(BaseMarkerIconTarget.propertyText(for: .symbol(systemName: "gamecontroller"), key: "kind"), "gamepad-2")
        XCTAssertEqual(BaseMarkerIconTarget.propertyText(for: .emoji("🍕"), key: "kind"), "🍕")
        XCTAssertEqual(BaseMarkerIconTarget.propertyText(for: .emoji("🍕"), key: "icon"), "🍕")
        XCTAssertEqual(BaseMarkerIconTarget.propertyText(for: .symbol(systemName: "car.side"), key: "kind"), "car.side",
                       "An SF Symbol without a Lucide twin is written as itself.")
    }

    // MARK: A placed note's icon

    func testAPlacedNoteCarriesTheIconItsIconPropertyNamesAndNothingElse() {
        func entries(_ text: String, key: String = "icon") -> [BaseFrontmatterEntry] {
            [BaseFrontmatterEntry(key: "coordinates", node: .sequence([.scalar(text: "48.85", isPlain: true), .scalar(text: "2.35", isPlain: true)])),
             BaseFrontmatterEntry(key: key, node: .scalar(text: text, isPlain: true))]
        }
        XCTAssertEqual(PlacedNote.icon(in: entries("LiMapPin")), .symbol(systemName: "mappin"))
        XCTAssertEqual(PlacedNote.icon(in: entries("🍕", key: "Icon")), .emoji("🍕"), "The property in any capitals.")
        XCTAssertEqual(PlacedNote.icon(in: entries("car.side")), .symbol(systemName: "car.side"))
        XCTAssertNil(PlacedNote.icon(in: entries("LiMapPin", key: "kind")), "Only the `icon` property is the note's icon.")
        XCTAssertNil(PlacedNote.icon(in: entries("")))
        XCTAssertNil(PlacedNote.icon(in: [BaseFrontmatterEntry(key: "icon", node: .sequence([.scalar(text: "LiMapPin", isPlain: true)]))]),
                     "A list names no icon, as the rest of Graphite reads it.")
    }
}
