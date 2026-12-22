import Foundation
import CoreGraphics

/// The order text boxes are read in, as a person reads a page: from the top down, and
/// boxes whose tops are about level from left to right, all as the page is shown.
public enum PDFTextBoxReadingOrder {
    /// Tops no further than this below the first box of a row, in points, are in that row, as
    /// boxes placed by hand rarely line up exactly.
    public static let levelTolerancePoints: Double = 8

    /// The boxes in reading order on a page shown turned by quarter turns clockwise.
    public static func sorted(_ boxes: [PDFTextBox], pageQuarterTurns: Int) -> [PDFTextBox] {
        let turns = ((pageQuarterTurns % 4) + 4) % 4
        let placed = boxes.map { box in (box: box, topLeft: shownTopLeft(of: box.annotationBounds, quarterTurns: turns)) }
        let fromTheTop = placed.sorted { first, second in
            (first.topLeft.y, first.topLeft.x, first.box.name) < (second.topLeft.y, second.topLeft.x, second.box.name)
        }
        // Rows are formed first: "about level" compared box by box is no order, as a box can be
        // level with one above and one below it that are not level with each other.
        var rows: [[(box: PDFTextBox, topLeft: (x: Double, y: Double))]] = []
        for placedBox in fromTheTop {
            if let rowTop = rows.last?.first?.topLeft.y, placedBox.topLeft.y - rowTop <= levelTolerancePoints {
                rows[rows.count - 1].append(placedBox)
            } else {
                rows.append([placedBox])
            }
        }
        return rows.flatMap { row in
            row.sorted { first, second in (first.topLeft.x, first.box.name) < (second.topLeft.x, second.box.name) }.map(\.box)
        }
    }

    /// The corner of a page rectangle shown at the top left, as distances from the left and
    /// down from the top of the page as shown (the page's own origin cancels out in an order).
    static func shownTopLeft(of rectangle: CGRect, quarterTurns: Int) -> (x: Double, y: Double) {
        switch quarterTurns {
        case 1: (Double(rectangle.minY), Double(rectangle.minX))
        case 2: (-Double(rectangle.maxX), Double(rectangle.minY))
        case 3: (-Double(rectangle.maxY), -Double(rectangle.maxX))
        default: (Double(rectangle.minX), -Double(rectangle.maxY))
        }
    }
}
