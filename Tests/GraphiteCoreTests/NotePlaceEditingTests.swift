/**
 * File: NotePlaceEditingTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The place a map writes into a note (Docs/Map-pins-todo.md, decisions 1 and 2): the property chosen, the
 *              form kept, the numbers' spelling, and the new note's text.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 28/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NotePlaceEditingTests: XCTestCase {
    private let eiffelTower = BaseCoordinate(latitude: 48.858_370, longitude: 2.294_481)!

    private func applying(_ edit: MarkdownTextEdit?, to text: String) -> String {
        guard let edit else { return text }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testDegreesAreWrittenWithSixDecimalsAtMostAndAPoint() {
        XCTAssertEqual(NotePlaceEditing.formatted(48.858370123), "48.85837")
        XCTAssertEqual(NotePlaceEditing.formatted(-74.0), "-74")
        XCTAssertEqual(NotePlaceEditing.formatted(-0.0000001), "0", "A rounded negative zero is written as 0.")
        XCTAssertEqual(NotePlaceEditing.text(of: eiffelTower), "48.85837, 2.294481")
    }

    func testTheFormThePlaceIsWrittenInFollowsTheValue() {
        XCTAssertEqual(NotePlaceEditing.value(for: eiffelTower, replacing: .text("1, 2"), declaredType: nil), .text("48.85837, 2.294481"))
        XCTAssertEqual(NotePlaceEditing.value(for: eiffelTower, replacing: .list(["1", "2"]), declaredType: .multitext),
                       .list(["48.85837", "2.294481"]))
        XCTAssertEqual(NotePlaceEditing.value(for: eiffelTower, replacing: .empty, declaredType: nil), .list(["48.85837", "2.294481"]),
                       "An empty value gets the list Obsidian's Maps plugin documents.")
        XCTAssertEqual(NotePlaceEditing.value(for: eiffelTower, replacing: nil, declaredType: .text), .text("48.85837, 2.294481"),
                       "A property the vault types as text gets text.")
    }

    func testAPlaceIsReadFromTextAndFromAList() {
        XCTAssertEqual(NotePlaceEditing.coordinate(in: .text("48.85837, 2.294481")), eiffelTower)
        XCTAssertEqual(NotePlaceEditing.coordinate(in: .list(["48.85837", "2.294481"])), eiffelTower)
        XCTAssertFalse(NotePlaceEditing.isPlace(.text("Room 101")))
        XCTAssertFalse(NotePlaceEditing.isPlace(.empty))
    }

    func testThePlacePropertyChosenIsTheOneTheNoteWritesAPlaceInElseTheVaultsFirst() {
        let names = ["location", "coordinates"]
        XCTAssertEqual(NotePlaceEditing.propertyName(in: [NoteProperty(key: "Coordinates", value: .text("1, 2"))], placePropertyNames: names),
                       "Coordinates", "The note's own spelling of a property holding a place.")
        XCTAssertEqual(NotePlaceEditing.propertyName(in: [NoteProperty(key: "location", value: .text("Lausanne")),
                                                          NoteProperty(key: "coordinates", value: .list(["1", "2"]))], placePropertyNames: names),
                       "coordinates", "A property holding an address is not taken over while another holds a place.")
        XCTAssertEqual(NotePlaceEditing.propertyName(in: [NoteProperty(key: "coordinates", value: .empty)], placePropertyNames: names),
                       "coordinates", "An empty place property the note has.")
        XCTAssertEqual(NotePlaceEditing.propertyName(in: [], placePropertyNames: names), "location", "The vault's first place property.")
        XCTAssertEqual(NotePlaceEditing.propertyName(in: [], placePropertyNames: []), "coordinates")
    }

    func testAPlaceIsWrittenIntoANoteKeepingItsOtherPropertiesAndText() throws {
        let note = "---\ntags: [trip]\ncoordinates: \"1, 2\"\n---\n# Tower\n"
        let edit = try NotePlaceEditing.edit(setting: eiffelTower, in: note, placePropertyNames: ["coordinates"], selection: NSRange(location: 0, length: 0))
        XCTAssertEqual(applying(edit, to: note), "---\ntags: [trip]\ncoordinates: 48.85837, 2.294481\n---\n# Tower\n")

        let unplaced = "# Tower\n"
        let addition = try NotePlaceEditing.edit(setting: eiffelTower, in: unplaced, placePropertyNames: ["coordinates"],
                                                 selection: NSRange(location: 0, length: 0))
        let placed = applying(addition, to: unplaced)
        XCTAssertTrue(placed.hasPrefix("---\ncoordinates:\n  - "), placed)
        XCTAssertTrue(placed.hasSuffix("---\n# Tower\n"), placed)
        XCTAssertEqual(NotePlaceEditing.coordinate(in: try XCTUnwrap(placedValue(in: placed))), eiffelTower, "The place reads back.")
    }

    // MARK: Several places in one property

    private let geneva = BaseCoordinate(latitude: 46.2044, longitude: 6.1432)!
    private let cairo = BaseCoordinate(latitude: 30.0444, longitude: 31.2357)!

    func testSeveralPlacesAreReadFromPairsOfNumbersAndFromTexts() {
        XCTAssertEqual(NotePlaceEditing.places(in: .list(["48.85837", "2.294481", "46.2044", "6.1432"])), [eiffelTower, geneva])
        XCTAssertEqual(NotePlaceEditing.places(in: .list(["48.85837, 2.294481", "46.2044, 6.1432"])), [eiffelTower, geneva],
                       "As several places are typed by hand.")
        XCTAssertEqual(NotePlaceEditing.places(in: .list(["48.85837, 2.294481"])), [eiffelTower], "A text place whose property became a list.")
        XCTAssertEqual(NotePlaceEditing.places(in: .list(["48.85837", "2.294481", "48.85837", "2.294481"])), [eiffelTower], "Each place once.")
        XCTAssertEqual(NotePlaceEditing.places(in: .list(["48.85837", "2.294481", "35"])), [eiffelTower], "A number left over is no place.")
        XCTAssertEqual(NotePlaceEditing.places(in: .list(["48.85837", "2.294481", "95", "6"])), [eiffelTower], "Nor is a latitude past 90.")
        XCTAssertEqual(NotePlaceEditing.places(in: .list(["Paris", "Geneva"])), [])
    }

    func testSeveralPlacesAreWrittenSoThatObsidiansMapReadsTheFirst() {
        let written = NotePlaceEditing.value(for: [eiffelTower, geneva], replacing: .text("48.85837, 2.294481"), declaredType: nil)
        XCTAssertEqual(written, .list(["48.85837", "2.294481", "46.2044", "6.1432"]), "Its Maps plugin takes the first two items of a list.")
        XCTAssertEqual(NotePlaceEditing.places(in: written), [eiffelTower, geneva], "Both read back.")
        XCTAssertEqual(NotePlaceEditing.value(for: [geneva], replacing: written, declaredType: nil), .list(["46.2044", "6.1432"]))
        XCTAssertEqual(NotePlaceEditing.value(for: [], replacing: written, declaredType: nil), .list([]))
        XCTAssertEqual(NotePlaceEditing.value(for: [], replacing: .text("1, 2"), declaredType: nil), .empty)
    }

    func testOnlyValuesThatArePlacesAndNothingElseAreShownAsPlaces() {
        XCTAssertTrue(NotePlaceEditing.holdsOnlyPlaces(.list(["3", "5"])), "In a property that places notes, two numbers are a place.")
        XCTAssertFalse(NotePlaceEditing.holdsOnlyPlaces(.list(["48.85837", "2.294481", "home"])), "Writing the places anew would lose the word.")
        XCTAssertFalse(NotePlaceEditing.holdsOnlyPlaces(.list([])))
        XCTAssertFalse(NotePlaceEditing.isWrittenAsPlaces(.list(["3", "5"])), "Elsewhere they can be a score,")
        XCTAssertFalse(NotePlaceEditing.isWrittenAsPlaces(.list(["3.5", "4.5", "2.5", "5"])), "or ratings.")
        XCTAssertTrue(NotePlaceEditing.isWrittenAsPlaces(.list(["48.85837", "2.294481", "46.2044", "6.1432"])))
        XCTAssertTrue(NotePlaceEditing.isWrittenAsPlaces(.list(["48.85837, 2.294481", "46.2044, 6.1432"])))
        XCTAssertTrue(NotePlaceEditing.isWrittenAsPlaces(.text("48.85837, 2.294481")))
        XCTAssertTrue(NotePlaceEditing.isWrittenAsPlaces(.text("[-33.8568, 151.2153]")), "The brackets some notes write around a place.")
    }

    func testPairsOfPlainNumbersInOneTextArePlacesOnlyInAPlaceProperty() {
        let gridSquares = PropertyValue.list(["3, 4", "5, 6"])
        XCTAssertTrue(NotePlaceEditing.holdsOnlyPlaces(gridSquares), "In a property that places notes they are places.")
        XCTAssertFalse(NotePlaceEditing.isWrittenAsPlaces(gridSquares), "Elsewhere they stay the list they are.")
        XCTAssertFalse(NotePlaceEditing.isWrittenAsPlaces(.list(["3.5, 4.5", "2.25, 5"])))
        XCTAssertFalse(NotePlaceEditing.isWrittenAsPlaces(.list(["48.85837, 2.294481", "5, 6"])), "One pair that may be a score is enough.")
        XCTAssertFalse(NotePlaceEditing.isWrittenAsPlaces(.text("3, 4")), "A score takes another value, not another place.")
        XCTAssertFalse(NotePlaceEditing.canBePickedOnMap(gridSquares), "The place chosen would replace every pair.")
        XCTAssertTrue(NotePlaceEditing.canBePickedOnMap(.text("48.85, 2.29")), "One place can be, however few its decimals.")
        XCTAssertTrue(NotePlaceEditing.canBePickedOnMap(.list(["48.85837, 2.294481", "46.2044, 6.1432"])))
    }

    func testMovingOneOfSeveralPlacesKeepsTheOthers() throws {
        let note = "---\ncoordinates:\n  - \"48.85837\"\n  - \"2.294481\"\n  - \"46.2044\"\n  - \"6.1432\"\n---\nTrip\n"
        let draggedFrom = try XCTUnwrap(BaseCoordinate(latitude: 46.204_400_4, longitude: 6.143_199_7))
        let edit = try NotePlaceEditing.edit(setting: cairo, movedFrom: draggedFrom, in: note, placePropertyNames: ["coordinates"],
                                             selection: NSRange(location: 0, length: 0))
        XCTAssertEqual(NotePlaceEditing.places(in: try XCTUnwrap(placedValue(in: applying(edit, to: note)))), [eiffelTower, cairo])
    }

    func testANewNoteHasOnlyItsPlace() throws {
        let text = NotePlaceEditing.newNoteText(placedAt: eiffelTower, placePropertyNames: ["location", "coordinates"])
        XCTAssertTrue(text.hasPrefix("---\nlocation:\n"), text)
        XCTAssertTrue(text.hasSuffix("---\n"), text)
        XCTAssertEqual(NotePlaceEditing.coordinate(in: try XCTUnwrap(placedValue(in: text, key: "location"))), eiffelTower)
    }

    private func placedValue(in text: String, key: String = "coordinates") -> PropertyValue? {
        let source = text as NSString
        let yaml = try? MarkdownSemantics.parse(source.substring(to: FrontmatterLocator.length(in: source))).frontmatter
        return yaml.flatMap { yaml in NoteProperties.parse(yaml) }?.first { property in property.key == key }?.value
    }
}
