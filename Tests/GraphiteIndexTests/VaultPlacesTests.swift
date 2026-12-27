/**
 * File: VaultPlacesTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: The notes the map view places, read from the index.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.1
 * Date: 27/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

/// The notes the map view places, read from the index.
final class VaultPlacesTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "PlacesVault", for: self).root
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Travel"), withIntermediateDirectories: true)
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
    }

    private func write(_ text: String, to relativePath: String) throws {
        try Data(text.utf8).write(to: vault.appendingPathComponent(relativePath))
    }

    func testThePlacePropertiesPlaceNotesAndOtherValuesDoNot() async throws {
        try write("---\ncoordinates: [48.8566, 2.3522]\n---\n# Paris\n", to: "Travel/Paris.md")
        try write("---\nlocation: \"46.5197, 6.6323\"\n---\n# Lausanne\n", to: "Travel/Lausanne.md")
        try write("---\nlocation:\n  - \"40.7128\"\n  - \"-74.0060\"\n---\n# New York\n", to: "Travel/New York.md")
        // Both properties: `coordinates` is read first, as Bases reads it.
        try write("---\nlocation: [0, 0]\ncoordinates: [35.6762, 139.6503]\n---\n# Tokyo\n", to: "Travel/Tokyo.md")
        // Not coordinates: an address, a city as a mapping, decimal commas, a latitude past 90.
        try write("---\nlocation: 10 Downing Street, London\n---\n", to: "Travel/Address.md")
        try write("---\nlocation:\n  city: Lausanne\n---\n", to: "Travel/City.md")
        try write("---\ncoordinates: \"48,85, 2,35\"\n---\n", to: "Travel/Decimal commas.md")
        try write("---\ncoordinates: [95, 10]\n---\n", to: "Travel/Too far north.md")
        try write("# No properties\n", to: "Plain.md")
        _ = try await index.reconcile(root: vault)

        // The names a vault with Map View installed reads.
        let places = try await index.placedNotes(propertyNames: ["coordinates", "location"])
        let coordinatesByPath = Dictionary(uniqueKeysWithValues: places.map { place in (place.path.rawValue, place.coordinate) })

        XCTAssertEqual(Set(coordinatesByPath.keys), ["Travel/Paris.md", "Travel/Lausanne.md", "Travel/New York.md", "Travel/Tokyo.md"])
        XCTAssertEqual(coordinatesByPath["Travel/Paris.md"], BaseCoordinate(latitude: 48.8566, longitude: 2.3522))
        XCTAssertEqual(coordinatesByPath["Travel/Lausanne.md"], BaseCoordinate(latitude: 46.5197, longitude: 6.6323))
        XCTAssertEqual(coordinatesByPath["Travel/New York.md"], BaseCoordinate(latitude: 40.7128, longitude: -74.0060))
        XCTAssertEqual(coordinatesByPath["Travel/Tokyo.md"], BaseCoordinate(latitude: 35.6762, longitude: 139.6503))

        let defaultPlaces = try await index.placedNotes()
        XCTAssertEqual(defaultPlaces.map(\.path.rawValue).sorted(), ["Travel/Paris.md", "Travel/Tokyo.md"],
                       "Without Map View, `location` places nothing.")
    }

    func testANoteWithSeveralPlacesIsPlacedAtEachWithItsIcon() async throws {
        try write("---\nicon: 🚂\ncoordinates: [48.8566, 2.3522, 46.2044, 6.1432]\n---\n# Trip\n", to: "Travel/Trip.md")
        try write("---\ncoordinates:\n  - \"30.0444, 31.2357\"\n  - \"-12.0464, -77.0428\"\n---\n# Far trip\n", to: "Travel/Far trip.md")
        _ = try await index.reconcile(root: vault)

        let places = try await index.placedNotes()
        let trip = places.filter { place in place.path.stem == "Trip" }
        XCTAssertEqual(trip.map(\.coordinate), [BaseCoordinate(latitude: 48.8566, longitude: 2.3522), BaseCoordinate(latitude: 46.2044, longitude: 6.1432)])
        XCTAssertEqual(trip.compactMap(\.icon).count, 2)
        XCTAssertEqual(places.filter { place in place.path.stem == "Far trip" }.map(\.coordinate),
                       [BaseCoordinate(latitude: 30.0444, longitude: 31.2357), BaseCoordinate(latitude: -12.0464, longitude: -77.0428)])
        XCTAssertEqual(Set(places.map(\.id)).count, 4, "Each place is a marker of its own.")
    }

    func testAVaultsOwnPropertyPlacesNotesInTheFormsItsPluginWrites() async throws {
        // The real vault: Geocoding Properties writes `Coordonnées: lat,lng`, with or
        // without a space, and leaves the property empty when it found nothing.
        try write("---\nCoordonnées: 35.6459053,139.7002239\n---\n# 1LDK\n", to: "Travel/1LDK.md")
        try write("---\nCoordonnées: 43.64879055325513, -79.38156041948037\n---\n", to: "Travel/Toronto.md")
        try write("---\nCoordonnées:\n---\n", to: "Travel/Empty.md")
        _ = try await index.reconcile(root: vault)

        let places = try await index.placedNotes(propertyNames: ["Coordonnées", "coordinates"])
        XCTAssertEqual(places.map(\.path.rawValue).sorted(), ["Travel/1LDK.md", "Travel/Toronto.md"])
        let defaultPlaces = try await index.placedNotes()
        XCTAssertTrue(defaultPlaces.isEmpty, "Without the vault's own property nothing is placed.")
    }

    func testAPlaceFollowsTheNoteWhenItsPropertyChangesOrGoesAway() async throws {
        try write("---\ncoordinates: [48.8566, 2.3522]\n---\n", to: "Travel/Paris.md")
        _ = try await index.reconcile(root: vault)
        let firstPlaces = try await index.placedNotes()
        XCTAssertEqual(firstPlaces.map(\.coordinate), [try XCTUnwrap(BaseCoordinate(latitude: 48.8566, longitude: 2.3522))])

        try write("---\ncoordinates: [43.2965, 5.3698]\n---\n", to: "Travel/Paris.md")
        _ = try await index.reconcile(root: vault)
        let movedPlaces = try await index.placedNotes()
        XCTAssertEqual(movedPlaces.map(\.coordinate), [try XCTUnwrap(BaseCoordinate(latitude: 43.2965, longitude: 5.3698))])

        try write("# Paris, without a place\n", to: "Travel/Paris.md")
        _ = try await index.reconcile(root: vault)
        let remainingPlaces = try await index.placedNotes()
        XCTAssertTrue(remainingPlaces.isEmpty)
    }

    /// A placed note carries the icon its `icon` property names, read in the same query as its place, for its marker
    /// (Docs/Map-view-todo.md section 2); a note with an icon and no place is not placed.
    func testAPlacedNoteCarriesItsIcon() async throws {
        try write("---\ncoordinates: [48.8566, 2.3522]\nicon: LiLandmark\n---\n# Paris\n", to: "Travel/Paris.md")
        try write("---\nIcon: 🍕\ncoordinates: [41.9028, 12.4964]\n---\n# Rome\n", to: "Travel/Rome.md")
        try write("---\ncoordinates: [46.5197, 6.6323]\n---\n# Lausanne\n", to: "Travel/Lausanne.md")
        try write("---\nicon: LiStar\n---\n# Nowhere\n", to: "Nowhere.md")
        _ = try await index.reconcile(root: vault)

        let places = try await index.placedNotes()
        let iconsByPath = Dictionary(uniqueKeysWithValues: places.map { place in (place.path.rawValue, place.icon) })
        XCTAssertEqual(Set(iconsByPath.keys), ["Travel/Paris.md", "Travel/Rome.md", "Travel/Lausanne.md"])
        XCTAssertEqual(iconsByPath["Travel/Paris.md"], .symbol(systemName: "building.columns"))
        XCTAssertEqual(iconsByPath["Travel/Rome.md"], .emoji("🍕"))
        XCTAssertEqual(iconsByPath["Travel/Lausanne.md"], .some(nil))
        XCTAssertEqual(places.first { place in place.path.rawValue == "Travel/Rome.md" }?.coordinate,
                       BaseCoordinate(latitude: 41.9028, longitude: 12.4964), "Reading the icon changes nothing of the place.")
    }
}
