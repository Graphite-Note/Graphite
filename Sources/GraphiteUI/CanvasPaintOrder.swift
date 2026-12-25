/**
 * File: CanvasPaintOrder.swift
 * ----------------------------
 * Layer: UI
 * Description: The order in which a canvas's distant cards and its connections are painted, many of one color together:
 *              a card over another in the file is over it far out too.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import SwiftUI
import GraphiteCore

/// Which distant cards are painted together, and in what order.
enum CanvasPaintOrder {
    /// Cards of one color, filled and outlined together.
    struct Batch: Equatable {
        let color: CanvasColor?
        /// Their places in the list of cards painted.
        var positions: [Int]
    }

    /// Each batch is a fill and an outline of its own at every frame of a pan, so there are at most this many before the
    /// cards are painted by color alone.
    static let maximumRunCount = 200

    /// Cards that follow each other in the file with one color are painted together, so the order of the file is kept. A
    /// board with too many such runs is painted by color, the colors in the order they first come: always the same, or
    /// cards of two colors would trade places while the board moves.
    static func batches(ofColors colors: [CanvasColor?]) -> [Batch] {
        var runs: [Batch] = []
        for (position, color) in colors.enumerated() {
            if runs.last?.color == color, !runs.isEmpty {
                runs[runs.count - 1].positions.append(position)
            } else {
                runs.append(Batch(color: color, positions: [position]))
            }
        }
        guard runs.count > maximumRunCount else { return runs }
        var batches: [Batch] = []
        var batchIndexes: [CanvasColor?: Int] = [:]
        for run in runs {
            if let index = batchIndexes[run.color] {
                batches[index].positions += run.positions
            } else {
                batchIndexes[run.color] = batches.count
                batches.append(run)
            }
        }
        return batches
    }
}

/// The outlines of many shapes, those of one color as one path, in the order the colors first came. A dictionary's own
/// order changes from one drawing to the next, and lines that cross would trade places as the board moves.
struct CanvasPathsByColor {
    private(set) var inOrder: [(color: CanvasColor?, path: Path)] = []
    private var places: [CanvasColor?: Int] = [:]

    mutating func add(_ color: CanvasColor?, _ draw: (inout Path) -> Void) {
        let place = places[color] ?? inOrder.count
        if place == inOrder.count {
            places[color] = place
            inOrder.append((color, Path()))
        }
        draw(&inOrder[place].path)
    }
}
