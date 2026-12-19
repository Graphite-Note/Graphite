/**
 * File: DisplayFoldLayout.swift
 * -----------------------------
 * Layer: Core
 * Description: Where content goes on a display that folds, as iPhone Duo's inner display does: the largest part no
 *              fold crosses, the split fraction that puts a divider on the fold (down the split or across it), and an
 *              even column count over it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 19/12/2026
 */

import CoreGraphics

/// Where content goes on a display that folds, as iPhone Duo's inner display does. While the
/// display is partly folded the system reports each fold as a division: a band, in the
/// view's own coordinates, that content must not straddle. A band taller than wide is a fold
/// down the middle of a display held like a book; a band wider than tall is a fold across it.
public enum DisplayFoldLayout {
    /// The largest part of `container` that no division crosses, or `container` itself when
    /// none does. Equal parts go to the leading (or top) one, where reading starts, and parts
    /// within `nearlyEqualLengthPoints` of each other count as equal: a display an odd number of
    /// points wide leaves one side of a centred fold a point larger, and which side that is says
    /// nothing about where content belongs.
    public static func largestUndividedRegion(of container: CGRect, divisions: [CGRect]) -> CGRect {
        var regions = [container]
        for division in divisions {
            regions = regions.flatMap { region in parts(of: region, besides: division) }
        }
        return regions.reduce(nil) { (largest: CGRect?, region: CGRect) in
            guard let largest else { return region }
            // Parts beside one fold share its length, the longer edge of each; the difference of
            // their areas over it is how much longer one is across the fold.
            let sharedLengthPoints = max(region.width, region.height, largest.width, largest.height)
            let areaDifference = region.width * region.height - largest.width * largest.height
            return areaDifference > nearlyEqualLengthPoints * sharedLengthPoints ? region : largest
        } ?? container
    }

    /// How much longer than another a part beside a fold must be to count as the larger.
    private static let nearlyEqualLengthPoints: CGFloat = 2

    /// The split fraction that centres a divider `dividerThicknessPoints` thick on the first
    /// fold that separates the split's sides: a fold down the middle for sides side by side, a
    /// fold across for sides one above the other. `splitLengthPoints` is the split's width
    /// (side by side) or height (one above the other); the sides share what the divider
    /// leaves, the first side taking the fraction. Nil when no such fold crosses the split or
    /// the fraction that reaches it falls outside `allowedRange`.
    public static func splitFraction(dividingAt divisions: [CGRect], splitLengthPoints: CGFloat, dividerThicknessPoints: CGFloat,
                                     direction: SplitDirection, allowedRange: ClosedRange<Double>) -> Double? {
        let sidesLengthPoints = splitLengthPoints - dividerThicknessPoints
        let separatesSides: (CGRect) -> Bool = { division in
            direction == .sideBySide ? isFoldDownTheMiddle(division) : !isFoldDownTheMiddle(division)
        }
        let foldMiddle: (CGRect) -> CGFloat = { division in direction == .sideBySide ? division.midX : division.midY }
        guard sidesLengthPoints > 0,
              let fold = divisions.first(where: { division in
                  separatesSides(division) && foldMiddle(division) > 0 && foldMiddle(division) < splitLengthPoints
              })
        else { return nil }
        let fraction = Double((foldMiddle(fold) - dividerThicknessPoints / 2) / sidesLengthPoints)
        return allowedRange.contains(fraction) ? fraction : nil
    }

    /// How many columns of at least `minimumColumnWidthPoints`, `spacingPoints` apart, fit in
    /// `availableWidthPoints`. Over a fold the count is even, so the fold falls between two
    /// columns rather than through tiles; one column stays one.
    public static func columnCount(availableWidthPoints: CGFloat, minimumColumnWidthPoints: CGFloat, spacingPoints: CGFloat,
                                   isDividedByFold: Bool) -> Int {
        guard minimumColumnWidthPoints > 0 else { return 1 }
        let fittingCount = max(Int(((availableWidthPoints + spacingPoints) / (minimumColumnWidthPoints + spacingPoints)).rounded(.down)), 1)
        guard isDividedByFold, fittingCount > 1 else { return fittingCount }
        return fittingCount - fittingCount % 2
    }

    /// Whether any fold runs down the middle of a view `widthPoints` wide.
    public static func hasFoldDownTheMiddle(_ divisions: [CGRect], widthPoints: CGFloat) -> Bool {
        divisions.contains { division in isFoldDownTheMiddle(division) && division.maxX > 0 && division.minX < widthPoints }
    }

    private static func isFoldDownTheMiddle(_ division: CGRect) -> Bool { division.height >= division.width }

    /// The parts of `region` on either side of `division`; the region whole when the
    /// division does not cross it.
    private static func parts(of region: CGRect, besides division: CGRect) -> [CGRect] {
        guard region.intersects(division) else { return [region] }
        if isFoldDownTheMiddle(division) {
            let leading = CGRect(x: region.minX, y: region.minY, width: max(division.minX - region.minX, 0), height: region.height)
            let trailing = CGRect(x: division.maxX, y: region.minY, width: max(region.maxX - division.maxX, 0), height: region.height)
            return [leading, trailing].filter { part in part.width > 0 }
        }
        let top = CGRect(x: region.minX, y: region.minY, width: region.width, height: max(division.minY - region.minY, 0))
        let bottom = CGRect(x: region.minX, y: division.maxY, width: region.width, height: max(region.maxY - division.maxY, 0))
        return [top, bottom].filter { part in part.height > 0 }
    }
}
