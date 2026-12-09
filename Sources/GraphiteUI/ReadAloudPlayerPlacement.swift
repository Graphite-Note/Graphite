/**
 * File: ReadAloudPlayerPlacement.swift
 * ------------------------------------
 * Layer: UI
 * Description: Where Read Aloud's floating player sits and how wide it is: at its chosen edge, moved while the line being
 *              read would be under it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import SwiftUI

/// Where the floating player can sit: at the top or bottom edge, leading, centered or
/// trailing. The bottom center is where it starts.
enum ReadAloudPlayerPosition: String, CaseIterable {
    case topLeading, top, topTrailing, bottomLeading, bottom, bottomTrailing

    var alignment: Alignment {
        switch self {
        case .topLeading: .topLeading
        case .top: .top
        case .topTrailing: .topTrailing
        case .bottomLeading: .bottomLeading
        case .bottom: .bottom
        case .bottomTrailing: .bottomTrailing
        }
    }

    var isTop: Bool { self == .topLeading || self == .top || self == .topTrailing }

    /// The same place at the other edge.
    var flipped: ReadAloudPlayerPosition {
        switch self {
        case .topLeading: .bottomLeading
        case .top: .bottom
        case .topTrailing: .bottomTrailing
        case .bottomLeading: .topLeading
        case .bottom: .top
        case .bottomTrailing: .topTrailing
        }
    }

    /// The others at the same edge, nearest first.
    var neighborsAtSameEdge: [ReadAloudPlayerPosition] {
        switch self {
        case .topLeading: [.top, .topTrailing]
        case .top: [.topLeading, .topTrailing]
        case .topTrailing: [.top, .topLeading]
        case .bottomLeading: [.bottom, .bottomTrailing]
        case .bottom: [.bottomLeading, .bottomTrailing]
        case .bottomTrailing: [.bottom, .bottomLeading]
        }
    }

    /// Where a drag that ends at a point leaves the player: the window's thirds across and
    /// halves down.
    static func nearest(to point: CGPoint, in container: CGRect) -> ReadAloudPlayerPosition {
        guard container.width > 0, container.height > 0 else { return .bottom }
        let isTop = point.y < container.midY
        let third = (point.x - container.minX) / container.width
        switch (isTop, third) {
        case (true, ..<(1.0 / 3)): return .topLeading
        case (true, ...(2.0 / 3)): return .top
        case (true, _): return .topTrailing
        case (false, ..<(1.0 / 3)): return .bottomLeading
        case (false, ...(2.0 / 3)): return .bottom
        default: return .bottomTrailing
        }
    }
}

/// Places the floating player so it never covers the line being read: at its chosen place
/// while the highlighted words are clear of it, otherwise at the other edge, otherwise
/// beside it at the same edge.
enum ReadAloudPlayerPlacement {
    #if os(macOS)
    /// The Mac's row has a section's buttons too (`ReadAloudFloatingPlayer.sectionButton`).
    static let panelWidth: CGFloat = 420
    #else
    static let panelWidth: CGFloat = 360
    #endif

    /// 360 points, or the window's width less its margins on a phone.
    static func panelWidth(in containerWidth: CGFloat) -> CGFloat {
        guard containerWidth > 0 else { return panelWidth }
        return min(panelWidth, max(280, containerWidth - 2 * sideMargin))
    }
    /// Room around the panel: from the window's edges, below the toolbar and tab strip at
    /// the top, and for the close button on its corner.
    static let sideMargin: CGFloat = 20
    static let topInset: CGFloat = 70
    static let bottomInset: CGFloat = 18
    /// How close the highlighted words may come to the panel.
    static let clearance: CGFloat = 16

    static func insets(for position: ReadAloudPlayerPosition) -> EdgeInsets {
        EdgeInsets(top: position.isTop ? topInset : 0, leading: sideMargin, bottom: position.isTop ? 0 : bottomInset, trailing: sideMargin)
    }

    /// The panel's frame at a position, in the container's coordinates.
    static func frame(for position: ReadAloudPlayerPosition, panelSize: CGSize, in container: CGRect) -> CGRect {
        let insets = insets(for: position)
        let x: CGFloat
        switch position {
        case .topLeading, .bottomLeading: x = container.minX + insets.leading
        case .top, .bottom: x = container.midX - panelSize.width / 2
        case .topTrailing, .bottomTrailing: x = container.maxX - insets.trailing - panelSize.width
        }
        let y = position.isTop ? container.minY + insets.top : container.maxY - insets.bottom - panelSize.height
        return CGRect(x: x, y: y, width: panelSize.width, height: panelSize.height)
    }

    /// The saved place, unless the highlighted words or something covering the window (the
    /// system's floating Pencil palette) would be under the panel there.
    static func position(saved: ReadAloudPlayerPosition, panelSize: CGSize, in container: CGRect, avoiding highlight: CGRect?,
                         covered: [CGRect] = []) -> ReadAloudPlayerPosition {
        let coveredFrames = covered.filter { frame in !frame.isNull && !frame.isEmpty }
        guard panelSize.width > 0, container.width > 0, (highlight.map { !$0.isEmpty } ?? false) || !coveredFrames.isEmpty else { return saved }
        func isUncovered(_ position: ReadAloudPlayerPosition) -> Bool {
            let panel = frame(for: position, panelSize: panelSize, in: container)
            return !coveredFrames.contains { coveredFrame in coveredFrame.intersects(panel) }
        }
        func isClear(_ position: ReadAloudPlayerPosition) -> Bool {
            guard isUncovered(position) else { return false }
            guard let highlight, !highlight.isEmpty else { return true }
            return !frame(for: position, panelSize: panelSize, in: container).insetBy(dx: -clearance, dy: -clearance).intersects(highlight)
        }
        let candidates = [saved, saved.flipped] + saved.neighborsAtSameEdge + saved.flipped.neighborsAtSameEdge
        return candidates.first(where: isClear) ?? candidates.first(where: isUncovered) ?? saved.flipped
    }

    /// Where a panel let go of at `offset` from `panelFrame` lands: the place nearest where the
    /// flick was heading, and the speed toward it the settling spring starts with.
    static func thrown(from panelFrame: CGRect, offset: CGSize, in container: CGRect,
                       velocity: CGVector) -> (destination: ReadAloudPlayerPosition, relativeVelocity: Double) {
        let released = CGPoint(x: panelFrame.midX + offset.width, y: panelFrame.midY + offset.height)
        let destination = ReadAloudPlayerPosition.nearest(to: GestureMotion.projectedPoint(from: released, velocity: velocity), in: container)
        let destinationFrame = frame(for: destination, panelSize: panelFrame.size, in: container)
        let relativeVelocity = GestureMotion.relativeVelocity(velocity: velocity, from: released,
                                                              to: CGPoint(x: destinationFrame.midX, y: destinationFrame.midY))
        return (destination, relativeVelocity)
    }

    /// How far past the window's edge a dragged panel may stretch, in points, however far
    /// the finger goes.
    static let dragStretchCeiling: CGFloat = 48

    /// How far a panel at `panelFrame` follows a finger that has moved by `translation`: one
    /// to one while it stays inside the window, rubber-banded past its edges.
    static func followedOffset(_ translation: CGSize, panelFrame: CGRect, in container: CGRect) -> CGSize {
        guard !panelFrame.isEmpty, !container.isEmpty else { return translation }
        let centerX = GestureMotion.rubberBanded(panelFrame.midX + translation.width,
                                                 lower: container.minX + panelFrame.width / 2, upper: container.maxX - panelFrame.width / 2,
                                                 ceiling: dragStretchCeiling)
        let centerY = GestureMotion.rubberBanded(panelFrame.midY + translation.height,
                                                 lower: container.minY + panelFrame.height / 2, upper: container.maxY - panelFrame.height / 2,
                                                 ceiling: dragStretchCeiling)
        return CGSize(width: centerX - panelFrame.midX, height: centerY - panelFrame.midY)
    }
}
