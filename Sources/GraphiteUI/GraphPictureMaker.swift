/**
 * File: GraphPictureMaker.swift
 * -----------------------------
 * Layer: UI
 * Description: Keeps a very large graph's picture up to date with its layout and its view, painting one picture at
 *              a time away from the main thread and only the latest asked for.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// What a graph's picture is painted from, besides its frame: the graph's nodes and links by
/// index and where the layout has them, as `GraphCanvasModel` holds them.
struct GraphPictureContents: Sendable {
    let nodes: [GraphNode]
    let positions: [SIMD2<Double>]
    let radii: [Double]
    let groupIndexes: [Int?]
    let edgeIndexes: [(source: Int, target: Int)]
    let neighborIndexes: [Set<Int>]
}

/// The picture of a graph too large to draw a path per node each frame (`GraphCanvasModel.drawsNodesAsPicture`).
/// The model hands it the graph as the layout moves, the canvas the frame as the view moves or
/// the style changes; it paints off the main thread, one painting at a time, and a painting
/// asked for meanwhile paints only the latest contents and frame once the current one is done.
/// Until then the canvas shows the last picture, moved and scaled to the view.
@MainActor @Observable
final class GraphPictureMaker {
    /// The latest picture painted; nil before the first, and after the graph changes.
    private(set) var picture: GraphNodePicture?
    @ObservationIgnored private var contents: GraphPictureContents?
    @ObservationIgnored private var frame: GraphPictureFrame?
    /// The frame of the last painting started, which a short pan does not paint again (`GraphPictureFrame.isServed(as:)`).
    @ObservationIgnored private var paintedFrame: GraphPictureFrame?
    @ObservationIgnored private var painting: Task<Void, Never>?
    @ObservationIgnored private var paintsAgain = false

    /// The graph as it is now, as after a step of the layout or a change of the groups.
    func show(_ contents: GraphPictureContents) {
        self.contents = contents
        paintLatest()
    }

    /// The view and style the picture is for, as after a pan, a pinch, a new focus or a theme change.
    /// A short pan keeps the picture, moved; the next change of the graph paints for the frame given last.
    func show(_ frame: GraphPictureFrame) {
        guard frame != self.frame else { return }
        self.frame = frame
        if let paintedFrame, paintedFrame.isServed(as: frame) { return }
        paintLatest()
    }

    /// Lets the picture go with the graph it showed, as when another graph is loaded or the view goes.
    func clear() {
        painting?.cancel()
        painting = nil
        paintsAgain = false
        contents = nil
        paintedFrame = nil
        picture = nil
    }

    private func paintLatest() {
        guard painting == nil else {
            paintsAgain = true
            return
        }
        guard let contents, let frame, contents.positions.count == contents.nodes.count else { return }
        let focusedNeighborIndexes = frame.style.focusedIndex.flatMap { focusedIndex in
            contents.neighborIndexes.indices.contains(focusedIndex) ? contents.neighborIndexes[focusedIndex] : nil
        } ?? []
        let request = GraphPictureRequest(frame: frame, positions: contents.positions, radii: contents.radii,
                                          nodes: contents.nodes, groupIndexes: contents.groupIndexes, edgeIndexes: contents.edgeIndexes,
                                          focusedNeighborIndexes: focusedNeighborIndexes)
        paintedFrame = frame
        painting = Task { [weak self] in
            let picture = await Task.detached(priority: .userInitiated) { GraphPicturePainter.paint(request) }.value
            // Cancelled when the graph it showed was let go (`clear()`).
            guard let self, !Task.isCancelled else { return }
            self.painting = nil
            if let picture { self.picture = picture }
            if self.paintsAgain {
                self.paintsAgain = false
                self.paintLatest()
            }
        }
    }
}
