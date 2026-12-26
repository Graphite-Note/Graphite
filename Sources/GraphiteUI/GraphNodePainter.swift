/**
 * File: GraphNodePainter.swift
 * ----------------------------
 * Layer: UI
 * Description: Draws the graph's nodes in one frame, each color resolved once however many nodes have it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

import SwiftUI
import GraphiteCore

/// Draws the nodes of one frame. A graph has thousands of nodes in a handful of colors, and turning a color into what is
/// drawn costs more than drawing a node in it, as does reading the model again for each node, which SwiftUI takes note of
/// every time: both are done once a frame.
@MainActor
struct GraphNodePainter {
    /// What a node is colored by, and whether it steps back: the nodes that share both share a color.
    private struct Coloring: Hashable {
        enum Source: Hashable {
            case accent
            case group(Int)
            case kind(GraphNode.Kind)
        }

        let source: Source
        let isDimmed: Bool
    }

    private let nodes: [GraphNode]
    private let radii: [Double]
    private let groupIndexes: [Int?]
    private let viewport: GraphViewport
    private let emphasis: GraphEmphasis
    private let look: GraphCanvasLook
    private var shadings: [Coloring: GraphicsContext.Shading] = [:]

    init(model: GraphCanvasModel, viewport: GraphViewport, emphasis: GraphEmphasis, look: GraphCanvasLook) {
        nodes = model.graph.nodes
        radii = model.radii
        groupIndexes = model.groupIndexes
        self.viewport = viewport
        self.emphasis = emphasis
        self.look = look
    }

    mutating func drawNode(at index: Int, in context: inout GraphicsContext, at point: CGPoint) {
        let radius = viewport.screenRadius(ofNodeRadius: radii[index] * look.display.nodeSizeMultiplier)
        let circle = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
        let shading = shading(ofNodeAt: index, in: context)
        if GraphPalette.isDrawnHollow(nodes[index].kind) {
            context.stroke(circle, with: shading, style: Self.hollowNodeStroke)
        } else {
            context.fill(circle, with: shading)
        }
    }

    private static let hollowNodeStroke = StrokeStyle(lineWidth: GraphCanvasRenderer.hollowNodeLinePoints,
                                                      dash: [GraphCanvasRenderer.hollowNodeDashPoints, GraphCanvasRenderer.hollowNodeDashPoints])

    private mutating func shading(ofNodeAt index: Int, in context: GraphicsContext) -> GraphicsContext.Shading {
        let coloring = Coloring(source: colorSource(ofNodeAt: index), isDimmed: emphasis.isDimmed(index))
        if let shading = shadings[coloring] { return shading }
        let shading = context.resolve(.color(color(from: coloring.source).opacity(coloring.isDimmed ? GraphCanvasRenderer.dimmedNodeOpacity : 1)))
        shadings[coloring] = shading
        return shading
    }

    /// The accent for the open or focused node, else the color of the group that colors it,
    /// else its kind's in the palette.
    private func colorSource(ofNodeAt index: Int) -> Coloring.Source {
        if emphasis.isAccented(index) { return .accent }
        if let groupIndex = groupIndexes[index], look.groupColoring.color(ofGroup: groupIndex) != nil { return .group(groupIndex) }
        return .kind(nodes[index].kind)
    }

    private func color(from source: Coloring.Source) -> Color {
        switch source {
        case .accent: look.accent
        case .group(let groupIndex): look.groupColoring.color(ofGroup: groupIndex) ?? look.accent
        case .kind(let kind): Color(NoteThemeStyle.platformColor(look.palette.color(of: kind)))
        }
    }
}
