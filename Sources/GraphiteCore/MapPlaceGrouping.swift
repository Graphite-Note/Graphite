/**
 * File: MapPlaceGrouping.swift
 * ----------------------------
 * Layer: Core
 * Description: Notes placed at the same spot on a map, gathered into one group: a base's map and the Map panel draw one
 *              pin with a count for each group, and its card pages through the notes there.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import Foundation

/// Places closer than a few metres are one place: two notes with the same coordinates, or coordinates typed with a few
/// digits less, would otherwise draw one pin over the other, and only the top one could be tapped.
public enum MapPlaceGrouping {
    /// How close two places are to count as one, in metres: closer than any map zooms in far enough to part them.
    public static let samePlaceDistanceMeters: Double = 10

    /// The Earth's mean radius, in metres.
    private static let earthRadiusMeters: Double = 6_371_008.8

    /// The great-circle distance between two places, in metres.
    public static func distanceMeters(from start: BaseCoordinate, to end: BaseCoordinate) -> Double {
        let startLatitude = start.latitude * .pi / 180
        let endLatitude = end.latitude * .pi / 180
        let latitudeChange = endLatitude - startLatitude
        let longitudeChange = (end.longitude - start.longitude) * .pi / 180
        let halfChordSquared = sin(latitudeChange / 2) * sin(latitudeChange / 2)
            + cos(startLatitude) * cos(endLatitude) * sin(longitudeChange / 2) * sin(longitudeChange / 2)
        return 2 * earthRadiusMeters * atan2(sqrt(halfChordSquared), sqrt(max(0, 1 - halfChordSquared)))
    }

    /// Whether every place lies within `samePlaceDistanceMeters` of the first: a group of pins no zoom can part.
    public static func areAtOnePlace(_ coordinates: [BaseCoordinate]) -> Bool {
        guard let first = coordinates.first else { return false }
        return coordinates.dropFirst().allSatisfy { coordinate in distanceMeters(from: first, to: coordinate) <= samePlaceDistanceMeters }
    }

    /// `items` gathered by place, in their order: each item joins the first group whose first place is within
    /// `samePlaceDistanceMeters` of its own, and the groups come in the order of their first items. An item alone at
    /// its place is a group of one.
    ///
    /// Places are filed in cells about the size of that distance, so an item is compared only with the groups of the
    /// cells around its own: thousands of notes are grouped in one pass, not by comparing every pair.
    public static func groups<Item>(of items: [Item], coordinate: (Item) -> BaseCoordinate) -> [[Item]] {
        var groups: [[Item]] = []
        var groupPlaces: [BaseCoordinate] = []
        var groupsByCell: [Cell: [Int]] = [:]
        for item in items {
            let place = coordinate(item)
            let cell = Cell(place)
            let nearbyGroup = cell.neighborhood.lazy
                .flatMap { nearbyCell in groupsByCell[nearbyCell] ?? [] }
                .filter { groupNumber in distanceMeters(from: groupPlaces[groupNumber], to: place) <= samePlaceDistanceMeters }
                .min()
            if let nearbyGroup {
                groups[nearbyGroup].append(item)
            } else {
                groupsByCell[cell, default: []].append(groups.count)
                groups.append([item])
                groupPlaces.append(place)
            }
        }
        return groups
    }

    /// A square of the map about `samePlaceDistanceMeters` on a side at the equator, and narrower in longitude toward
    /// the poles, so a place's same-place neighbours are always in its cell or the cells around it.
    private struct Cell: Hashable {
        /// About `samePlaceDistanceMeters` of latitude, in degrees.
        private static let latitudeSize = samePlaceDistanceMeters / 111_000
        let row: Int
        let column: Int
        /// The number of columns around the world at this row, so a cell's neighbours wrap at ±180°.
        let columnsAroundTheWorld: Int

        init(row: Int, column: Int, columnsAroundTheWorld: Int) {
            self.row = row
            self.column = column
            self.columnsAroundTheWorld = columnsAroundTheWorld
        }

        init(_ place: BaseCoordinate) {
            row = Int((place.latitude / Self.latitudeSize).rounded(.down))
            let columns = Self.columnsAroundTheWorld(atRow: row)
            columnsAroundTheWorld = columns
            column = Int(((place.longitude + 180) / 360 * Double(columns)).rounded(.down)) % columns
        }

        /// Fewer, wider columns toward the poles: at the narrowest latitude of the row (the one nearer a pole) a column
        /// is still at least `samePlaceDistanceMeters` wide. Rows at the poles hold one column.
        private static func columnsAroundTheWorld(atRow row: Int) -> Int {
            let nearerPoleLatitude = min(90, max(abs(Double(row)), abs(Double(row + 1))) * latitudeSize)
            let circumferenceMeters = 2 * .pi * 6_371_008.8 * cos(nearerPoleLatitude * .pi / 180)
            return max(1, Int((circumferenceMeters / samePlaceDistanceMeters).rounded(.down)))
        }

        /// This cell and those around it. Rows above and below have their own column counts, so their columns are found
        /// by longitude, two on each side: a place anywhere in this cell can be a column's width from the mapped one.
        var neighborhood: [Cell] {
            var cells: [Cell] = []
            for rowOffset in -1...1 {
                let nearbyRow = row + rowOffset
                let columns = rowOffset == 0 ? columnsAroundTheWorld : Self.columnsAroundTheWorld(atRow: nearbyRow)
                let middleColumn = rowOffset == 0 ? column : Int((Double(column) + 0.5) / Double(columnsAroundTheWorld) * Double(columns))
                for columnOffset in -2...2 {
                    let nearbyColumn = ((middleColumn + columnOffset) % columns + columns) % columns
                    let nearbyCell = Cell(row: nearbyRow, column: nearbyColumn, columnsAroundTheWorld: columns)
                    if !cells.contains(nearbyCell) { cells.append(nearbyCell) }
                }
            }
            return cells
        }
    }
}
