/**
 * File: PropertyAnotherValueTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Adding a value to a property that holds one: which properties take another, what the command is called,
 *              how its field starts, and what Pick on Map does with the places a value has.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PropertyAnotherValueTests: XCTestCase {
    private func canBeAdded(to value: PropertyValue, name: String = "place", declaredType: PropertyType? = nil) -> Bool {
        PropertyAnotherValue.canBeAdded(to: value, ofPropertyNamed: name, declaredType: declaredType)
    }

    func testTextLinksAndNumbersTakeAnotherValue() {
        XCTAssertTrue(canBeAdded(to: .text("Lyon")))
        XCTAssertTrue(canBeAdded(to: .text("[[Paris]]"), declaredType: .text))
        XCTAssertTrue(canBeAdded(to: .number(791_234_567)), "A second telephone number.")
    }

    func testValuesOfAnotherKindAndPropertiesOfOneValueTakeNone() {
        XCTAssertFalse(canBeAdded(to: .empty), "The first value is typed in its field.")
        XCTAssertFalse(canBeAdded(to: .text(" ")))
        XCTAssertFalse(canBeAdded(to: .list(["Lyon"])), "A list has its own field or +.")
        XCTAssertFalse(canBeAdded(to: .checkbox(true)))
        XCTAssertFalse(canBeAdded(to: .date("2026-12-27")))
        XCTAssertFalse(canBeAdded(to: .unsupported("a: 1")))
        XCTAssertFalse(canBeAdded(to: .text("One line\nand another")))
        XCTAssertFalse(canBeAdded(to: .number(4), declaredType: .number), "The vault types it as one number.")
        XCTAssertFalse(canBeAdded(to: .text("🚂"), name: "Icon"), "A note has one icon")
        XCTAssertFalse(canBeAdded(to: .text("[[Train.png]]"), name: NoteBanner.propertyKey), "and one cover.")
    }

    func testBesideLinksTheFieldStartsAsALink() {
        XCTAssertEqual(PropertyAnotherValue.title(for: ["[[Paris]]"]), "Add Another Link")
        XCTAssertEqual(PropertyAnotherValue.startingText(for: ["[[Paris]]", "[[Geneva|the lake]]"]), "[[")
        XCTAssertEqual(PropertyAnotherValue.title(for: ["Lyon"]), "Add Another Value")
        XCTAssertEqual(PropertyAnotherValue.startingText(for: ["[[Paris]]", "Lyon"]), "")
        XCTAssertEqual(PropertyAnotherValue.startingText(for: []), "", "An empty list starts empty.")
    }

    func testPickOnMapReplacesThePlaceItIsOpenForOrAddsOne() throws {
        let paris = try XCTUnwrap(BaseCoordinate(latitude: 48.8584, longitude: 2.2945))
        let geneva = try XCTUnwrap(BaseCoordinate(latitude: 46.2044, longitude: 6.1432))
        let cairo = try XCTUnwrap(BaseCoordinate(latitude: 30.0444, longitude: 31.2357))
        XCTAssertEqual(PropertyPlacePick.another.places([paris, geneva], choosing: cairo), [paris, geneva, cairo])
        XCTAssertNil(PropertyPlacePick.another.startingPlace(among: [paris]), "One more place opens without a pin.")
        XCTAssertEqual(PropertyPlacePick.place(at: 1).places([paris, geneva], choosing: cairo), [paris, cairo])
        XCTAssertEqual(PropertyPlacePick.place(at: 1).startingPlace(among: [paris, geneva]), geneva)
        XCTAssertEqual(PropertyPlacePick.place(at: 0).places([], choosing: cairo), [cairo], "An empty place property's first place.")
    }
}
