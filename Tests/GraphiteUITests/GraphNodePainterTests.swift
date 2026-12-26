/**
 * File: GraphNodePainterTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The colors the graph's nodes are drawn in: their kind's, their group's, the open note's accent, and the
 *              fainter ones of nodes that step back, with several nodes sharing a color in one frame.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// The painter keeps a color once it is resolved, so what must hold is that no node is drawn in another node's.
@MainActor
final class GraphNodePainterTests: XCTestCase {
    private static let viewSize = CGSize(width: 300, height: 100)
    private static let palette = GraphPalette(appearance: .light, accent: ThemeColor(red: 0.3, green: 0.4, blue: 0.9))
    private static let accent = ThemeColor(red: 1, green: 0, blue: 0)
    /// Fifty points apart, from the left; the third shares the first one's color, and the fifth is in the group.
    private static let nodes = [GraphNode(id: "First.md", kind: .note), GraphNode(id: "travel", kind: .tag), GraphNode(id: "Second.md", kind: .note),
                                GraphNode(id: "Photo.png", kind: .attachment), GraphNode(id: "Grouped.md", kind: .note)]

    func testEveryNodeIsDrawnInItsOwnColorThoughTheColorsAreShared() async throws {
        let image = try await drawnGraph(focusedIndex: nil, openIndex: nil)
        assertColor(of: image, atNode: 0, is: Self.palette.note)
        assertColor(of: image, atNode: 1, is: Self.palette.tag)
        assertColor(of: image, atNode: 2, is: Self.palette.note)
        assertColor(of: image, atNode: 3, is: Self.palette.attachment)
        assertColor(of: image, atNode: 4, is: ThemeColor(red: 0, green: 1, blue: 0))
    }

    func testTheOpenNoteIsDrawnInTheAccentAndTheOthersOfItsKindAreNot() async throws {
        let image = try await drawnGraph(focusedIndex: nil, openIndex: 2)
        assertColor(of: image, atNode: 2, is: Self.accent)
        assertColor(of: image, atNode: 0, is: Self.palette.note)
    }

    func testANodeThatStepsBackIsFainterThanOneOfTheSameKindThatDoesNot() async throws {
        // The tag is focused and linked to the first note alone.
        let image = try await drawnGraph(focusedIndex: 1, openIndex: nil)
        assertColor(of: image, atNode: 1, is: Self.accent)
        assertColor(of: image, atNode: 0, is: Self.palette.note)
        XCTAssertEqual(pixel(of: image, atNode: 2).alpha, GraphCanvasRenderer.dimmedNodeOpacity, accuracy: 0.02)
        XCTAssertEqual(pixel(of: image, atNode: 4).alpha, GraphCanvasRenderer.dimmedNodeOpacity, accuracy: 0.02)
    }

    // MARK: Helpers

    /// The graph as `GraphCanvas` draws it, its nodes on a line and too small for names.
    private func drawnGraph(focusedIndex: Int?, openIndex: Int?) async throws -> CGImage {
        let nodes = Self.nodes
        let group = GraphColorGroup(identifier: UUID(), query: "file:Grouped", colorHex: "#00FF00")
        let graph = LinkGraph(nodes: nodes, edges: [GraphEdge(source: nodes[1].id, target: nodes[0].id)])
        let groupColoring = GraphGroupColoring(groups: [group], vaultGraph: graph)
        let places = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { index, node in (node.id, SIMD2(Double(index) * 50 - 100, 0)) })
        let model = GraphCanvasModel()
        await model.load(graph, forces: GraphLayout.Forces(), previousPositions: places, groupIndexByIdentifier: groupColoring.groupIndexByIdentifier)
        model.stop()
        XCTAssertEqual(model.positions, nodes.compactMap { node in places[node.id] }, "The nodes are where the pixels are read.")
        var display = GraphDisplayOptions()
        display.nodeSizeMultiplier = 2
        let look = GraphCanvasLook(display: display, palette: Self.palette, accent: Color(NoteThemeStyle.platformColor(Self.accent)),
                                   groupColoring: groupColoring, showsArrows: false, alwaysShowsNames: false)
        let emphasis = GraphEmphasis(focusedIndex: focusedIndex, openIndex: openIndex, neighborIndexes: model.neighborIndexes)
        let renderer = ImageRenderer(content: Canvas { context, size in
            GraphCanvasRenderer(model: model, viewport: GraphViewport(), emphasis: emphasis, look: look).draw(in: &context, size: size)
        }.frame(width: Self.viewSize.width, height: Self.viewSize.height))
        return try XCTUnwrap(renderer.cgImage)
    }

    /// The pixel at a node's center, as straight (not premultiplied) sRGB.
    private func pixel(of image: CGImage, atNode index: Int) -> (red: Double, green: Double, blue: Double, alpha: Double) {
        var bytes = [UInt8](repeating: 0, count: 4)
        let point = CGPoint(x: Self.viewSize.width / 2 + Double(index) * 50 - 100, y: Self.viewSize.height / 2)
        bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.draw(image, in: CGRect(x: -point.x, y: point.y - Self.viewSize.height + 1, width: Self.viewSize.width, height: Self.viewSize.height))
        }
        let alpha = Double(bytes[3]) / 255
        guard alpha > 0 else { return (0, 0, 0, 0) }
        return (Double(bytes[0]) / 255 / alpha, Double(bytes[1]) / 255 / alpha, Double(bytes[2]) / 255 / alpha, alpha)
    }

    private func assertColor(of image: CGImage, atNode index: Int, is color: ThemeColor, file: StaticString = #filePath, line: UInt = #line) {
        let drawn = pixel(of: image, atNode: index)
        XCTAssertEqual(drawn.alpha, 1, accuracy: 0.02, file: file, line: line)
        XCTAssertEqual(drawn.red, color.red, accuracy: 0.03, file: file, line: line)
        XCTAssertEqual(drawn.green, color.green, accuracy: 0.03, file: file, line: line)
        XCTAssertEqual(drawn.blue, color.blue, accuracy: 0.03, file: file, line: line)
    }
}
