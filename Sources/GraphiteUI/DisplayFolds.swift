/**
 * File: DisplayFolds.swift
 * ------------------------
 * Layer: UI
 * Description: The folds the system reports for a partly folded display, read from a view's geometry, and the
 *              modifier that lays a view drawn over others out beside the fold.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 19/12/2026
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
