/**
 * File: DisplayFolds.swift
 * ------------------------
 * Layer: UI
 * Description: The folds the system reports for a partly folded display, read from a view's geometry, and the
 *              modifier that lays a view drawn over others out beside the fold.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// The folds of a partly folded display (iPhone Duo's inner display), as the system reports
/// them: its active division regions, in the geometry's own coordinates. Empty on a display
/// that does not fold, on a flat one, before iOS 27.1 and on the Mac.
enum DisplayFolds {
    static func activeDivisions(in geometry: GeometryProxy) -> [CGRect] {
        #if os(iOS)
        if #available(iOS 27.1, *) {
            return geometry.reservedRegions(kind: .division).filter(\.isActive).map(\.frame)
        }
        #endif
        return []
    }
}

extension GridItem {
    /// The columns of a grid beside a fold, their tops level. The grid takes `alignment: .leading`, as their places are exact.
    static func columns(_ columns: [FoldedGridColumn]) -> [GridItem] {
        columns.map { column in GridItem(.fixed(column.widthPoints), spacing: column.spacingAfterPoints, alignment: .top) }
    }
}

extension EnvironmentValues {
    /// Folds that stand in for the system's, in the coordinates of the view placed beside them: a
    /// made-up fold for a test on a display that is not partly folded. Nil, the default, reads the
    /// system's folds.
    @Entry var standInDisplayFoldDivisions: [CGRect]? = nil
}

extension View {
    /// Lays the view out in the largest part of the space offered to it that no fold crosses,
    /// as system alerts and sheets move aside on a partly folded display; with no fold it
    /// gets the whole space, placed by `alignment`. For a view drawn over others (a palette,
    /// a banner, a floating player), which would otherwise sit across the fold.
    func placedBesideDisplayFold(alignment: Alignment) -> some View {
        modifier(BesideDisplayFoldPlacement(alignment: alignment))
    }
}

/// Keeps a bar as wide as the view on the side of a fold its container leaves whole (`region`), so no button and no field
/// lies across the fold; with no fold the region is the whole container.
struct WholeSideOfFold: ViewModifier {
    let region: CGRect
    let widthPoints: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: region.width)
            .frame(maxWidth: .infinity, alignment: region.minX > 0 ? .trailing : region.width < widthPoints ? .leading : .center)
    }
}

/// The layout of `placedBesideDisplayFold(alignment:)`.
private struct BesideDisplayFoldPlacement: ViewModifier {
    let alignment: Alignment
    @Environment(\.standInDisplayFoldDivisions) private var standInDivisions

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            let region = DisplayFoldLayout.largestUndividedRegion(of: CGRect(origin: .zero, size: geometry.size),
                                                                  divisions: standInDivisions ?? DisplayFolds.activeDivisions(in: geometry))
            content.frame(width: region.width, height: region.height, alignment: alignment)
                .offset(x: region.minX, y: region.minY)
        }
    }
}
