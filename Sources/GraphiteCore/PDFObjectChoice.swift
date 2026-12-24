/**
 * File: PDFObjectChoice.swift
 * ---------------------------
 * Layer: Core
 * Description: What the keyboard does with the objects of a PDF page, as plain values: the order Tab goes through them,
 *              how far an arrow key moves one, whether one must be scrolled to, and where a new shape is drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import CoreGraphics

/// The order Tab and VoiceOver go through a page's objects: from the top down, and from the left among those that begin
/// about level.
public enum PDFObjectReadingOrder {
    /// Objects whose tops are this close, in points of the page, are read as one row: two boxes put side by side by hand are
    /// seldom level to the point.
    public static let sameRowPoints: CGFloat = 10

    /// The positions in `shownFrames` in the order they are read. The frames are those of the page as it is shown, with the
    /// vertical axis running down (`PDFShownPage.shownRectangle`). Objects in one place keep the order they were given in.
    ///
    /// Rows are formed from the top: "about level" compared object by object is no order, as the first and second of three
    /// can be level, the second and third too, and the first and third not.
    public static func positions(ofShownFrames shownFrames: [CGRect]) -> [Int] {
        let fromTheTop = shownFrames.indices.sorted { first, second in
            (shownFrames[first].minY, first) < (shownFrames[second].minY, second)
        }
        var ordered: [Int] = []
        var row: [Int] = []
        func endRow() {
            ordered += row.sorted { first, second in (shownFrames[first].minX, first) < (shownFrames[second].minX, second) }
            row = []
        }
        for position in fromTheTop {
            if let rowStart = row.first, shownFrames[position].minY - shownFrames[rowStart].minY > sameRowPoints { endRow() }
            row.append(position)
        }
        endRow()
        return ordered
    }

    /// The object Tab chooses after the one at `chosenPosition` of the order, or Shift-Tab before it; with none chosen, the
    /// first or the last. Nil past the end, where the keyboard goes on to the window's next control.
    public static func position(after chosenPosition: Int?, isBackward: Bool, count: Int) -> Int? {
        let next: Int = if let chosenPosition {
            chosenPosition + (isBackward ? -1 : 1)
        } else {
            isBackward ? count - 1 : 0
        }
        return (0..<count).contains(next) ? next : nil
    }

    /// Whether an object is to be scrolled to once it is chosen or moved: when its frame is not wholly shown, or, for one
    /// too large to be, when nothing of it is.
    public static func isOutOfView(_ frame: CGRect, visibleArea: CGRect) -> Bool {
        let fits = frame.width <= visibleArea.width && frame.height <= visibleArea.height
        return fits ? !visibleArea.contains(frame) : !visibleArea.intersects(frame)
    }
}

/// An arrow key pressed while an object of a page is chosen.
public enum PDFObjectArrow: Sendable, CaseIterable {
    case left, right, up, down

    /// How far an arrow key moves an object, and with Shift, in points of the page.
    public static let stepPoints: CGFloat = 1
    public static let largeStepPoints: CGFloat = 10
    /// A move shorter than this is a rounding of the numbers, as at the page's edge, and no step of the history.
    private static let shortestMovePoints: CGFloat = 0.001

    /// The move in the page's own coordinates: the arrow points the way it does on screen, whatever the page's turn.
    public func pageMove(isLargeStep: Bool, quarterTurnsClockwise: Int) -> CGVector {
        let step = isLargeStep ? Self.largeStepPoints : Self.stepPoints
        let (rightward, downward): (CGFloat, CGFloat) = switch self {
        case .left: (-step, 0)
        case .right: (step, 0)
        case .up: (0, -step)
        case .down: (0, step)
        }
        return PDFShownPage.pageVector(rightward: rightward, downward: downward, quarterTurnsClockwise: quarterTurnsClockwise)
    }

    public static func isMove(from start: CGPoint, to end: CGPoint) -> Bool {
        hypot(end.x - start.x, end.y - start.y) > shortestMovePoints
    }
}

/// Where a shape placed from the keyboard is drawn, which a drag of the pointer says otherwise.
public enum PDFNewShapePlace {
    /// The size of a new shape on the page as it is shown, in points of the page; at most half the page's.
    static let size = CGSize(width: 120, height: 80)

    /// The two points the shape is drawn between, around `center`: from its top left to its bottom right as shown, or, for
    /// a line, an arrow or a strip of tape, level from the left to the right.
    public static func ends(around center: CGPoint, isLevel: Bool, cropBox: CGRect, quarterTurnsClockwise: Int) -> (start: CGPoint, end: CGPoint) {
        let isSideways = quarterTurnsClockwise % 2 != 0
        let shownPageSize = isSideways ? CGSize(width: cropBox.height, height: cropBox.width) : cropBox.size
        let halfWidth = min(size.width, shownPageSize.width / 2) / 2
        let halfHeight = isLevel ? 0 : min(size.height, shownPageSize.height / 2) / 2
        let toEnd = PDFShownPage.pageVector(rightward: halfWidth, downward: halfHeight, quarterTurnsClockwise: quarterTurnsClockwise)
        return (CGPoint(x: center.x - toEnd.dx, y: center.y - toEnd.dy), CGPoint(x: center.x + toEnd.dx, y: center.y + toEnd.dy))
    }
}
