/**
 * File: LibraryArrival.swift
 * --------------------------
 * Layer: UI
 * Description: How the library's tiles and documents arrive: a folder from the side it was entered from, a file grown out
 *              of its tile and the library drawn back in around it, and which changes of a folder's tiles are animated.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// Whether the folder shown now was entered from the one before it, left for one around it, or neither.
enum LibraryFolderDirection: Equatable {
    case inward, outward, neither

    static func from(_ previous: VaultPath, to next: VaultPath) -> LibraryFolderDirection {
        if holds(previous, next) { return .inward }
        return holds(next, previous) ? .outward : .neither
    }

    private static func holds(_ folder: VaultPath, _ other: VaultPath) -> Bool {
        folder != other && (folder.rawValue.isEmpty || other.rawValue.hasPrefix(folder.rawValue + "/"))
    }

    /// How far to the side a folder's tiles come from, in points: from the trailing side going in, the leading one coming out.
    var arrivalOffset: CGFloat {
        switch self {
        case .inward: 44
        case .outward: -44
        case .neither: 0
        }
    }

    /// The tiles fade in, moving from their side on the iPad and the iPhone; a click on the Mac and Reduce Motion fade alone.
    @MainActor var insertion: AnyTransition {
        #if os(macOS)
        .opacity
        #else
        GraphiteMotion.isReduced || self == .neither ? .opacity : .opacity.combined(with: .offset(x: arrivalOffset))
        #endif
    }
}

/// Whether the tiles of a folder that changed travel to their new places: not in a folder of thousands, which the eye cannot
/// follow and the grid would pay for.
enum LibraryGridMotion {
    static let mostTilesAnimated = 2_000

    static func animates(from tileCount: Int, to newTileCount: Int) -> Bool {
        max(tileCount, newTileCount) <= mostTilesAnimated
    }
}

/// What has just come in front of the other: the library's home, or a document from it.
enum LibraryArrivalSide: Equatable { case home, document }

/// Where a view that just arrived starts from: its scale and the point it grows about.
struct LibraryArrivalStart: Equatable {
    var scale: CGFloat
    var anchor = UnitPoint.center

    /// A document grows out of the tile it was opened from, `tile` and `frame` in the window; without one, from a little
    /// smaller. The library comes back from a little larger, as if the document were left for what is around it.
    static func start(of side: LibraryArrivalSide, from tile: CGRect?, into frame: CGRect) -> LibraryArrivalStart {
        guard side == .document else { return LibraryArrivalStart(scale: 1.05) }
        guard let tile, frame.width > 0, frame.height > 0, frame.intersects(tile) else { return LibraryArrivalStart(scale: 0.94) }
        return LibraryArrivalStart(scale: min(max(tile.width / frame.width, 0.25), 0.94),
                                   anchor: UnitPoint(x: (tile.midX - frame.minX) / frame.width, y: (tile.midY - frame.minY) / frame.height))
    }
}

/// Draws the library's home or the document over it arriving. Only its drawing changes: nothing is laid out again.
struct LibraryArrival: ViewModifier {
    let side: LibraryArrivalSide
    /// Nil where the library is not the window's home.
    let library: LibraryModel?
    @State private var isWaiting: Bool
    @State private var start: LibraryArrivalStart

    init(side: LibraryArrivalSide, library: LibraryModel?) {
        self.side = side
        self.library = library
        // A click on the Mac is a command, whose change is there at once.
        #if os(macOS)
        let arrives = false
        #else
        let arrives = library?.pendingArrival == side
        #endif
        _isWaiting = State(initialValue: arrives)
        _start = State(initialValue: LibraryArrivalStart.start(of: side, from: nil, into: .zero))
    }

    func body(content: Content) -> some View {
        let scale = isWaiting && !GraphiteMotion.isReduced ? start.scale : 1, anchor = start.anchor, opacity: Double = isWaiting ? 0 : 1
        content
            .animation(GraphiteMotion.spring(for: .surface)) { drawn in drawn.scaleEffect(scale, anchor: anchor).opacity(opacity) }
            .onGeometryChange(for: CGRect.self) { geometry in geometry.frame(in: .global) } action: { frame in arrive(in: frame) }
    }

    private func arrive(in frame: CGRect) {
        guard let library, library.pendingArrival == side else { return }
        let tile = library.openingTileFrame
        library.arrivalWasDrawn()
        guard isWaiting else { return }
        start = LibraryArrivalStart.start(of: side, from: tile, into: frame)
        Task { isWaiting = false }
    }
}
