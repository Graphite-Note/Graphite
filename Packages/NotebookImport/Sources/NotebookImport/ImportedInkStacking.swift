/**
 * File: ImportedInkStacking.swift
 * -------------------------------
 * Layer: Planning
 * Description: Sorts a page's pictures, shapes and text boxes into those under its ink and those over it, with the least
 *              ink on the wrong side.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation

/// Gathers a page's strokes, pictures, shapes and text boxes in drawing order and stacks them as Graphite does, where all of a
/// page's ink is one layer with objects under it and over it (`PDFStackingOrder`).
///
/// The rule: an object goes to the side that leaves the least ink wrong, measured as the length of ink inside the area
/// it covers. Under the ink, the strokes drawn before it are wrong, since they show over it; over the ink, the strokes
/// drawn after it are, since it hides them. An object drawn over ink with nothing written on it later goes over the ink,
/// one that covers no ink stays under it (it looks the same, and what is written on it later shows), and one between
/// strokes goes to the better side and is reported. Highlighters are drawn after all other ink in Goodnotes, so every
/// object counts them as drawn later. Objects that touch each other keep their order: a group of them is parted at one
/// place, the lower ones under the ink and the upper ones over it.
struct ImportedInkStacking {
    struct Stacked: Equatable {
        /// Highlighters last where the source draws them over all other ink.
        var strokes: [ImportedStroke] = []
        var objectsUnderInk: [ImportedPageObject] = []
        var objectsOverInk: [ImportedPageObject] = []
        /// The positions in `objectsUnderInk` and `objectsOverInk` of the objects counted in the report.
        var countedPositionsUnderInk: Set<Int> = []
        var countedPositionsOverInk: Set<Int> = []

        /// Every picture, shape and text box of the page, those under the ink first.
        var objects: [ImportedPageObject] { objectsUnderInk + objectsOverInk }
    }

    /// Less ink than this is not counted: a stroke's end that touches an edge.
    static let shortestCountedLengthInPoints = 1.0

    private struct PlacedObject {
        let object: ImportedPageObject
        let strokeCountBefore: Int
    }

    /// The length of ink that would be on the wrong side of an object under the ink, and over it.
    private struct WrongInk {
        var underInk = 0.0
        var overInk = 0.0
    }

    private var strokes: [ImportedStroke] = []
    private var highlighterStrokes: [ImportedStroke] = []
    private var objects: [PlacedObject] = []

    /// `isOverAllOtherInk`: a Goodnotes highlighter, which is drawn last wherever it is in the drawing order.
    mutating func add(_ stroke: ImportedStroke, isOverAllOtherInk: Bool = false) {
        if isOverAllOtherInk { highlighterStrokes.append(stroke) } else { strokes.append(stroke) }
    }

    mutating func add(_ object: ImportedPageObject) {
        objects.append(PlacedObject(object: object, strokeCountBefore: strokes.count))
    }

    /// A shape a damaged source places far outside the page is left out and counted, as such a stroke is.
    mutating func add(_ shape: ImportedShape, tally: inout ImportReportTally) {
        if shape.isNearThePage { add(.shape(shape)) } else { tally.count(.pointsFarOutsidePage) }
    }

    /// The page's stacking. An object that ends up with ink on its wrong side is counted, unless it is only an outline:
    /// that covers ink no wider than its line.
    func stacked(tally: inout ImportReportTally) -> Stacked {
        var stacked = Stacked(strokes: strokes + highlighterStrokes)
        guard !objects.isEmpty else { return stacked }
        let areas = objects.map { placed in ImportedObjectArea(placed.object) }
        let wrongInk = wrongInk(under: areas, inkOf: stacked.strokes)
        let isOverInk = Self.sides(areas: areas, wrongInk: wrongInk)
        for (objectIndex, placed) in objects.enumerated() {
            let isOver = isOverInk[objectIndex]
            if isOver { stacked.objectsOverInk.append(placed.object) } else { stacked.objectsUnderInk.append(placed.object) }
            let wrongLength = isOver ? wrongInk[objectIndex].overInk : wrongInk[objectIndex].underInk
            guard wrongLength > 0, areas[objectIndex].isFilled else { continue }
            if isOver {
                tally.count(.stackedOverInk(placed.object.kind))
                stacked.countedPositionsOverInk.insert(stacked.objectsOverInk.count - 1)
            } else {
                tally.count(.stackedUnderInk(placed.object.kind))
                stacked.countedPositionsUnderInk.insert(stacked.objectsUnderInk.count - 1)
            }
        }
        return stacked
    }

    private func wrongInk(under areas: [ImportedObjectArea], inkOf strokesInOrder: [ImportedStroke]) -> [WrongInk] {
        let strokeBounds = strokesInOrder.map(ImportedObjectArea.bounds(of:))
        return objects.indices.map { objectIndex in
            let area = areas[objectIndex]
            var wrong = WrongInk()
            for (strokeIndex, stroke) in strokesInOrder.enumerated() where area.bounds.intersects(strokeBounds[strokeIndex]) {
                let length = area.inkLength(of: stroke)
                if strokeIndex < objects[objectIndex].strokeCountBefore { wrong.underInk += length } else { wrong.overInk += length }
            }
            if wrong.underInk < Self.shortestCountedLengthInPoints { wrong.underInk = 0 }
            if wrong.overInk < Self.shortestCountedLengthInPoints { wrong.overInk = 0 }
            return wrong
        }
    }

    /// Whether each object goes over the ink: each group of touching objects is parted where the least ink is wrong,
    /// with as many of them under the ink as that allows.
    private static func sides(areas: [ImportedObjectArea], wrongInk: [WrongInk]) -> [Bool] {
        var isOverInk = Array(repeating: false, count: areas.count)
        for group in groups(of: areas) {
            var wrongLength = group.reduce(0) { total, objectIndex in total + wrongInk[objectIndex].overInk }
            var leastWrongLength = wrongLength, countUnder = 0
            for (position, objectIndex) in group.enumerated() {
                wrongLength += wrongInk[objectIndex].underInk - wrongInk[objectIndex].overInk
                // The sums are of the same lengths in different orders, so equal ones can differ by a rounding error.
                if wrongLength <= leastWrongLength + 1e-6 {
                    leastWrongLength = min(leastWrongLength, wrongLength)
                    countUnder = position + 1
                }
            }
            for objectIndex in group.dropFirst(countUnder) { isOverInk[objectIndex] = true }
        }
        return isOverInk
    }

    /// The objects whose rectangles touch, directly or through others, each group in drawing order.
    private static func groups(of areas: [ImportedObjectArea]) -> [[Int]] {
        var groupOfObject = Array(areas.indices)
        func root(of objectIndex: Int) -> Int {
            var current = objectIndex
            while groupOfObject[current] != current { current = groupOfObject[current] }
            return current
        }
        for upperIndex in areas.indices {
            for lowerIndex in 0..<upperIndex where areas[upperIndex].bounds.intersects(areas[lowerIndex].bounds) {
                let first = root(of: upperIndex), second = root(of: lowerIndex)
                groupOfObject[max(first, second)] = min(first, second)
            }
            groupOfObject[upperIndex] = root(of: upperIndex)
        }
        let members = Dictionary(grouping: areas.indices, by: root(of:))
        return members.values.map { group in group.sorted() }
    }
}
