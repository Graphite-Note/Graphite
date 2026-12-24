/**
 * File: TabRowGeometry.swift
 * --------------------------
 * Layer: UI
 * Description: Where the tabs of a tab bar are, what moves when one is closed under the pointer or the bar changes width, and
 *              where a dragged tab would go.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import CoreGraphics
import Foundation

/// The tabs' places in their row, as last laid out. A reference, not state: the row is drawn the same whatever it holds.
@MainActor
final class TabRowGeometry {
    /// Each tab's horizontal extent, in the row's own coordinates, which scrolling does not change.
    private(set) var extents: [UUID: ClosedRange<CGFloat>] = [:]

    /// The widest a tab gets.
    nonisolated static let maximumTabWidth: CGFloat = 220
    /// The narrowest: its close button and the start of its title.
    nonisolated static let minimumTabWidth: CGFloat = 88

    /// The widest a tab gets in a row this wide: a row narrower than one whole tab (a side of iPhone Duo upright) shows
    /// the title shortened with its close button, rather than one end of the tab.
    nonisolated static func maximumTabWidth(inRowOfWidth rowWidth: CGFloat, inset: CGFloat) -> CGFloat {
        guard rowWidth > 0 else { return maximumTabWidth }
        return min(maximumTabWidth, max(minimumTabWidth, rowWidth - 2 * inset))
    }

    func setExtent(_ frame: CGRect, ofTab tabID: UUID) { extents[tabID] = frame.minX...max(frame.maxX, frame.minX) }

    func width(ofTab tabID: UUID) -> CGFloat? { extents[tabID].map { extent in extent.upperBound - extent.lowerBound } }

    /// Whether the row must scroll to show a tab whole once it shows only `shownRange`. A tab not laid out yet is
    /// scrolled to, and so is one that does not fit at all.
    func needsScroll(toShow tabID: UUID, in shownRange: ClosedRange<CGFloat>) -> Bool {
        guard let extent = extents[tabID] else { return true }
        return extent.lowerBound < shownRange.lowerBound || extent.upperBound > shownRange.upperBound
    }

    func keepExtents(ofTabs tabIDs: [UUID]) {
        let kept = Set(tabIDs)
        extents = extents.filter { entry in kept.contains(entry.key) }
    }
}

/// The part of the row of tabs its scroll view shows.
struct TabRowViewport: Equatable {
    let offset: CGFloat
    let width: CGFloat
    var shownRange: ClosedRange<CGFloat> { offset...(offset + max(width, 0)) }
}

/// The width the tab after a closed one takes while the pointer stays over the row, so that its close button comes under
/// the pointer and tabs can be closed one after another without aiming again, as in Safari.
struct ClosedTabRoom: Equatable {
    let closedTabID: UUID
    let nextTabID: UUID
    let width: CGFloat

    /// Nil for the last tab, which nothing follows, and for a tab never laid out.
    @MainActor
    init?(closing tabID: UUID, among tabIDs: [UUID], geometry: TabRowGeometry) {
        guard let position = tabIDs.firstIndex(of: tabID), tabIDs.indices.contains(position + 1), let width = geometry.width(ofTab: tabID) else { return nil }
        closedTabID = tabID
        nextTabID = tabIDs[position + 1]
        self.width = width
    }

    /// The width held for a tab: only once the closed one is gone, as a tab that could not be saved stays.
    func heldWidth(ofTab tabID: UUID, among tabIDs: [UUID]) -> CGFloat? {
        tabID == nextTabID && !tabIDs.contains(closedTabID) ? width : nil
    }
}

/// Where a tab dragged over the row would go, marked by a line before the tab at that place or after the last one.
struct TabInsertionMark: Equatable {
    private(set) var position: Int?

    /// A drag entered or left the drop area of a place. The areas report in either order as the drag passes from one to
    /// the next, so only the place marked now can take its mark away.
    mutating func dragChanged(over place: Int, isTargeted: Bool) {
        if isTargeted { position = place } else if position == place { position = nil }
    }
}
