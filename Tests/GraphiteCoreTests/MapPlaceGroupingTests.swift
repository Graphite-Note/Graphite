/**
 * File: MapPlaceGroupingTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Notes at the same place on a map gather into one group, in their order, and only within a few metres.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MapPlaceGroupingTests: XCTestCase {
    private struct Place: Equatable {
        let name: String
        let coordinate: BaseCoordinate
    }

    private func place(_ name: String, _ latitude: Double, _ longitude: Double) throws -> Place {
        Place(name: name, coordinate: try XCTUnwrap(BaseCoordinate(latitude: latitude, longitude: longitude)))
    }

    private func groupedNames(_ places: [Place]) -> [[String]] {
        MapPlaceGrouping.groups(of: places, coordinate: \.coordinate).map { group in group.map(\.name) }
    }

    func testNotesWithTheSameCoordinatesAreOneGroupInTheirOrder() throws {
        let places = [try place("Bakery", 46.5191, 6.5668), try place("Library", 46.5220, 6.5650),
                      try place("Bakery review", 46.5191, 6.5668), try place("Bakery photos", 46.5191, 6.5668)]
        XCTAssertEqual(groupedNames(places), [["Bakery", "Bakery review", "Bakery photos"], ["Library"]])
    }

    func testPlacesAFewMetresApartAreOneAndTwentyMetresApartAreTwo() throws {
        // 0.00005° of latitude is about 5.6 m, 0.0002° about 22 m.
        let places = [try place("Door", 48.85660, 2.35220), try place("Hall", 48.85665, 2.35220), try place("Garden", 48.85680, 2.35220)]
        XCTAssertEqual(groupedNames(places), [["Door", "Hall"], ["Garden"]])
    }

    func testPlacesOnBothSidesOfTheAntimeridianAreOneGroup() throws {
        let places = [try place("East", -16.5, 179.99997), try place("West", -16.5, -179.99997)]
        XCTAssertLessThan(MapPlaceGrouping.distanceMeters(from: places[0].coordinate, to: places[1].coordinate), 10)
        XCTAssertEqual(groupedNames(places), [["East", "West"]])
    }

    func testPlacesAcrossACellBorderAreStillOneGroup() throws {
        // Rows of cells are about 10 m of latitude: these two are 3 m apart on either side of whatever border falls
        // between them, at the equator, in Lausanne and near the pole.
        for latitude in [0.0, 46.5, 89.9] {
            for step in 0..<20 {
                let start = latitude + Double(step) * 0.000_013
                let places = [try place("South", start, 6.5), try place("North", start + 0.000_027, 6.500_01)]
                XCTAssertEqual(groupedNames(places), [["South", "North"]], "at \(start)")
            }
        }
    }

    func testDistanceIsTheGreatCircleDistance() throws {
        let lausanne = try XCTUnwrap(BaseCoordinate(latitude: 46.5197, longitude: 6.6323))
        let geneva = try XCTUnwrap(BaseCoordinate(latitude: 46.2044, longitude: 6.1432))
        XCTAssertEqual(MapPlaceGrouping.distanceMeters(from: lausanne, to: geneva), 51_000, accuracy: 1_000)
        XCTAssertEqual(MapPlaceGrouping.distanceMeters(from: lausanne, to: lausanne), 0, accuracy: 0.001)
    }

    func testOnlyPinsWithinAFewMetresAreAtOnePlace() throws {
        let door = try XCTUnwrap(BaseCoordinate(latitude: 48.85660, longitude: 2.35220))
        let hall = try XCTUnwrap(BaseCoordinate(latitude: 48.85665, longitude: 2.35220))
        let garden = try XCTUnwrap(BaseCoordinate(latitude: 48.85680, longitude: 2.35220))
        XCTAssertTrue(MapPlaceGrouping.areAtOnePlace([door, hall]))
        XCTAssertFalse(MapPlaceGrouping.areAtOnePlace([door, hall, garden]))
        XCTAssertFalse(MapPlaceGrouping.areAtOnePlace([]))
        XCTAssertTrue(MapPlaceGrouping.areAtOnePlace([garden]))
    }

    func testTenThousandNotesAreGroupedQuickly() throws {
        // A vault's worth of notes spread over a city, a hundred of them at each of a hundred places.
        var places: [Place] = []
        for placeNumber in 0..<100 {
            for noteNumber in 0..<100 {
                places.append(try place("\(placeNumber)-\(noteNumber)", 46.5 + Double(placeNumber) * 0.001, 6.6))
            }
        }
        let start = Date()
        let groups = MapPlaceGrouping.groups(of: places, coordinate: \.coordinate)
        XCTAssertEqual(groups.count, 100)
        XCTAssertTrue(groups.allSatisfy { group in group.count == 100 })
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
    }
}
