/**
 * File: PropertyPicturesTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Which properties hold pictures, and the value one has once files were chosen for it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore

final class PropertyPicturesTests: XCTestCase {
    func testAUsualNameHoldsPicturesInTheSingularAndThePlural() {
        for name in ["cover", "Image", "photos", "Pictures", "poster", "thumbnails", " banner "] { XCTAssertTrue(PropertyPictures.isUsualName(name), name) }
        for name in ["source", "icon", "covers2", "s", "photography", ""] { XCTAssertFalse(PropertyPictures.isUsualName(name), name) }
    }

    func testAValueHoldsPicturesWhenEachItemLinksToOne() {
        XCTAssertEqual(PropertyPictures.holdsPictures(.text("[[IMG_4821.jpg]]")), true)
        XCTAssertEqual(PropertyPictures.holdsPictures(.text("[[Trip/beach.HEIC|The beach]]")), true)
        XCTAssertEqual(PropertyPictures.holdsPictures(.text("[Photo 3](Trips%20%233/photo.png)")), true, "The link of a name no Wikilink can hold.")
        XCTAssertEqual(PropertyPictures.holdsPictures(.list(["[[a.png]]", "[[b.jpg]]"])), true)
        XCTAssertEqual(PropertyPictures.holdsPictures(.list(["[[a.png]]", "[[Lisbon]]"])), false)
        for text in ["[[Lisbon]]", "See [[a.png]]", "[[a.png]] and [[b.png]]", "https://example.com/a.png", "a.png"] {
            XCTAssertEqual(PropertyPictures.holdsPictures(.text(text)), false, text)
        }
        XCTAssertEqual(PropertyPictures.holdsPictures(.number(3)), false)
        for value in [PropertyValue.empty, .text(" "), .list([])] { XCTAssertNil(PropertyPictures.holdsPictures(value), "Nothing written says nothing.") }
    }

    func testMostOfTheVaultsLinksDecideForAnEmptyValue() {
        XCTAssertNil(PropertyPictures.holdsPictures(vaultValues: []), "No note writes a value: the name decides.")
        XCTAssertEqual(PropertyPictures.holdsPictures(vaultValues: [("[[a.png]]", 1), ("[[b.png]]", 2), ("[[Lisbon]]", 2), ("to do", 9)]), true)
        XCTAssertEqual(PropertyPictures.holdsPictures(vaultValues: [("[[a.png]]", 1), ("[[Lisbon]]", 5)]), false, "Counted by the notes that write them.")
        XCTAssertEqual(PropertyPictures.holdsPictures(vaultValues: [("https://example.com/a.png", 4)]), false, "A cover written as an address is typed.")
    }

    func testChosenFilesReplaceASingleValueAndJoinAList() {
        XCTAssertEqual(PropertyPictures.value(.empty, taking: ["[[a.png]]"], addsToList: false), .text("[[a.png]]"))
        XCTAssertEqual(PropertyPictures.value(.text("[[a.png]]"), taking: ["[[b.png]]"], addsToList: false), .text("[[b.png]]"))
        XCTAssertNil(PropertyPictures.value(.text("[[a.png]]"), taking: ["[[a.png]]"], addsToList: false), "Nothing changes.")
        XCTAssertEqual(PropertyPictures.value(.text("[[a.png]]"), taking: ["[[b.png]]"], addsToList: true), .list(["[[a.png]]", "[[b.png]]"]))
        XCTAssertEqual(PropertyPictures.value(.list(["[[a.png]]"]), taking: ["[[c.png]]", "[[a.png]]", "[[b.png]]"], addsToList: false),
                       .list(["[[a.png]]", "[[c.png]]", "[[b.png]]"]), "In the order chosen, each once; a list stays one.")
        XCTAssertNil(PropertyPictures.value(.list(["[[a.png]]"]), taking: ["[[a.png]]"], addsToList: true))
        XCTAssertEqual(PropertyPictures.value(.empty, taking: ["[[a.png]]"], addsToList: false, startsList: true), .list(["[[a.png]]"]))
        XCTAssertNil(PropertyPictures.value(.empty, taking: [], addsToList: true))
    }

    func testSeveralFilesOnASingleValueMakeAList() {
        for value in [PropertyValue.empty, .text("[[old.png]]")] {
            XCTAssertEqual(PropertyPictures.value(value, taking: ["[[a.png]]", "[[b.png]]"], addsToList: false), .list(["[[a.png]]", "[[b.png]]"]))
        }
        for name in ["cover", "Banner", "icon"] { XCTAssertTrue(PropertyPictures.holdsOnlyOne(name), name) }
        XCTAssertFalse(PropertyPictures.holdsOnlyOne("poster"))
    }

    func testAFileIsDroppedOnTextsAndListsOnly() {
        for value in [PropertyValue.empty, .text("Notebook"), .list(["[[a.png]]"])] {
            for type in [nil, PropertyType.text, .multitext] { XCTAssertTrue(PropertyPictures.takesFiles(value, declaredType: type)) }
        }
        for value in [PropertyValue.number(3), .checkbox(true), .date("2026-12-29"), .dateTime("2026-12-29T10:00")] {
            XCTAssertFalse(PropertyPictures.takesFiles(value, declaredType: nil))
        }
        for type in [PropertyType.number, .checkbox, .date, .datetime, .tags, .aliases] {
            XCTAssertFalse(PropertyPictures.takesFiles(.empty, declaredType: type), "An empty value of a type that holds no link.")
        }
    }

    func testAPhotoIsNamedAfterTheNoteAndTheProperty() {
        XCTAssertEqual(PropertyPictures.fileStem(forProperty: "cover", ofNoteNamed: "Trip to Lisbon"), "Trip to Lisbon cover")
        XCTAssertEqual(PropertyPictures.fileStem(forProperty: "photos: day/night #1", ofNoteNamed: "Trip"), "Trip photos daynight 1")
        XCTAssertEqual(PropertyPictures.fileStem(forProperty: "#", ofNoteNamed: "Trip"), "Trip picture")
    }
}
