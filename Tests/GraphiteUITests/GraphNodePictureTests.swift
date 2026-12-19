/**
 * File: GraphNodePictureTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The picture a very large graph is drawn from: what it paints where, how it follows the view, that its
 *              memory is the view's pixels whatever the number of nodes, and that a frame of 100,000 nodes costs the
 *              main thread what a frame of 10,000 does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif
@testable import GraphiteUI

@MainActor
final class GraphNodePictureTests: XCTestCase {
    private static let palette = GraphPalette(appearance: .light, accent: ThemeColor(red: 0.3, green: 0.4, blue: 0.9))
    private static let look = GraphCanvasLook(display: GraphDisplayOptions(), palette: palette, accent: .blue, groupColoring: GraphGroupColoring(),
                                              showsArrows: false, alwaysShowsNames: false)
    private static let viewSize = CGSize(width: 200, height: 200)

    // MARK: What it paints

    func testEachNodeIsPaintedInItsColorWhereItIsAndTheOpenNoteIsLeftToTheCanvas() throws {
        let nodes = [GraphNode(id: "Note.md", kind: .note), GraphNode(id: "travel", kind: .tag), GraphNode(id: "Open.md", kind: .note)]
        let positions: [SIMD2<Double>] = [SIMD2(0, 0), SIMD2(60, 0), SIMD2(-60, 0)]
        let emphasis = GraphEmphasis(focusedIndex: nil, openIndex: 2, neighborIndexes: [[], [], []])
        let picture = try XCTUnwrap(GraphPicturePainter.paint(request(nodes: nodes, positions: positions, emphasis: emphasis)))

        XCTAssertEqual(picture.image.width, Int((200 + GraphNodePicture.marginPoints * 2) * 2), "Painted at the screen's scale, with its margin.")
        assertColor(of: picture, at: CGPoint(x: 100, y: 100), is: Self.palette.note)
        assertColor(of: picture, at: CGPoint(x: 160, y: 100), is: Self.palette.tag)
        XCTAssertEqual(alpha(of: picture, at: CGPoint(x: 40, y: 100)), 0, accuracy: 0.01, "The canvas draws the open note, with its halo, over the picture.")
        XCTAssertEqual(alpha(of: picture, at: CGPoint(x: 100, y: 30)), 0, accuracy: 0.01, "Nothing is painted away from the nodes.")
    }

    func testWhileANodeIsFocusedTheNodesThatAreNotItsNeighborsStepBack() throws {
        let nodes = [GraphNode(id: "travel", kind: .tag), GraphNode(id: "Tokyo.md", kind: .note), GraphNode(id: "Physics.md", kind: .note)]
        let positions: [SIMD2<Double>] = [SIMD2(0, 0), SIMD2(60, 0), SIMD2(-60, 0)]
        let emphasis = GraphEmphasis(focusedIndex: 0, openIndex: nil, neighborIndexes: [[1], [0], []])
        let picture = try XCTUnwrap(GraphPicturePainter.paint(request(nodes: nodes, positions: positions, emphasis: emphasis, edges: [(1, 0)])))

        XCTAssertEqual(alpha(of: picture, at: CGPoint(x: 160, y: 100)), 1, accuracy: 0.01, "The focused node's neighbor keeps its color.")
        XCTAssertEqual(alpha(of: picture, at: CGPoint(x: 40, y: 100)), 0.25, accuracy: 0.02, "A node that is not a neighbor steps back.")
        XCTAssertEqual(alpha(of: picture, at: CGPoint(x: 100, y: 100)), 0, accuracy: 0.01, "The canvas draws the focused node, which moves with the finger.")
        XCTAssertEqual(alpha(of: picture, at: CGPoint(x: 120, y: 100)), 0, accuracy: 0.01, "The focused node's links are the canvas's too, in the accent.")
    }

    func testTheLinksThatAreNotTheFocusedNodesArePainted() throws {
        let nodes = [GraphNode(id: "First.md", kind: .note), GraphNode(id: "Second.md", kind: .note)]
        let positions: [SIMD2<Double>] = [SIMD2(-60, 0), SIMD2(60, 0)]
        let emphasis = GraphEmphasis(focusedIndex: nil, openIndex: nil, neighborIndexes: [[1], [0]])
        let picture = try XCTUnwrap(GraphPicturePainter.paint(request(nodes: nodes, positions: positions, emphasis: emphasis, edges: [(0, 1)])))

        XCTAssertGreaterThan(alpha(of: picture, at: CGPoint(x: 100, y: 100)), 0.1, "The link between the two nodes is painted.")
    }

    // MARK: Following the view

    func testAPicturePaintedForAnotherViewIsMovedAndScaledSoItsNodesStayUnderTheLayoutsPoints() throws {
        let nodes = [GraphNode(id: "Note.md", kind: .note)]
        let painted = GraphViewport(scale: 1, offset: SIMD2(10, -20))
        let picture = try XCTUnwrap(GraphPicturePainter.paint(request(nodes: nodes, positions: [.zero],
                                                                      emphasis: GraphEmphasis(focusedIndex: nil, openIndex: nil, neighborIndexes: [[]]),
                                                                      viewport: painted)))
        var shown = painted
        shown.zoom(to: 2.5, keepingInPlace: CGPoint(x: 70, y: 130), in: Self.viewSize)
        shown.move(by: SIMD2(-35, 12))
        let placement = picture.placement(for: shown, in: Self.viewSize)

        for position in [SIMD2<Double>(0, 0), SIMD2(40, -25), SIMD2(-80, 90)] {
            let paintedPoint = painted.screenPoint(position, in: Self.viewSize)
            let shownPoint = shown.screenPoint(position, in: Self.viewSize)
            XCTAssertEqual(paintedPoint.x * placement.scale + placement.translation.x, shownPoint.x, accuracy: 1e-9)
            XCTAssertEqual(paintedPoint.y * placement.scale + placement.translation.y, shownPoint.y, accuracy: 1e-9)
        }
    }

    func testAShortPanKeepsThePictureMovedAndALongerPanOrAZoomPaintsAgain() {
        let style = GraphPictureStyle(look: Self.look, emphasis: GraphEmphasis(focusedIndex: nil, openIndex: nil, neighborIndexes: []), environment: EnvironmentValues())
        let painted = GraphPictureFrame(viewport: GraphViewport(scale: 0.5, offset: SIMD2(10, 10)), size: Self.viewSize, displayScale: 2, style: style)
        func moved(by distance: SIMD2<Double>) -> GraphPictureFrame {
            var frame = painted
            frame.viewport.move(by: distance)
            return frame
        }
        let withinMargin = GraphPictureFrame.panWithoutPaintingPoints - 1
        XCTAssertTrue(painted.isServed(as: moved(by: SIMD2(withinMargin, -withinMargin))), "What slides in was painted in the margin.")
        XCTAssertFalse(painted.isServed(as: moved(by: SIMD2(GraphPictureFrame.panWithoutPaintingPoints, 0))))
        var zoomed = painted
        zoomed.viewport.zoom(to: 0.6, keepingInPlace: CGPoint(x: 100, y: 100), in: Self.viewSize)
        XCTAssertFalse(painted.isServed(as: zoomed), "A zoom paints the nodes at their new size.")
        var focused = painted
        focused.style.focusedIndex = 3
        XCTAssertFalse(painted.isServed(as: focused), "A focus dims the others.")
    }

    // MARK: Memory and frames at 100,000 nodes

    func testThePicturesMemoryIsTheViewsPixelsWhateverTheNodeCountAndPaintingKeepsNothing() throws {
        let size = CGSize(width: 834, height: 1210)
        let few = Self.spreadGraph(nodeCount: 1_000), many = Self.spreadGraph(nodeCount: 100_000)
        let fewPicture = try XCTUnwrap(GraphPicturePainter.paint(request(of: few, size: size)))
        let footprintBefore = ProcessResourceUsage.memoryFootprintBytes()
        for _ in 0..<4 {
            let manyPicture = try XCTUnwrap(GraphPicturePainter.paint(request(of: many, size: size)))
            XCTAssertEqual(manyPicture.byteCount, fewPicture.byteCount, "A picture of 100,000 nodes keeps the bytes of one of 1,000.")
        }
        let painted = GraphNodePicture.paintedRect(for: size)
        let pixelBytes = Int(painted.width * 2) * 4 * Int(painted.height * 2)
        XCTAssertLessThanOrEqual(fewPicture.byteCount, pixelBytes + 64 * Int(painted.height * 2), "The view's pixels and its margin, rows aligned.")
        let keptMegabytes = (Double(ProcessResourceUsage.memoryFootprintBytes()) - Double(footprintBefore)) / 1_048_576
        // One path per color kept 820 MB to 1 GB while a graph of this size settled (Docs/Graph-view-todo.md section 4).
        XCTAssertLessThan(keptMegabytes, 64, "Painting 100,000 nodes four times keeps nothing past its pictures.")
    }

    func testAFrameOfAGraphOf100000NodesCostsTheMainThreadWhatAFrameOf10000Does() async throws {
        let tenThousand = try await framesMilliseconds(nodeCount: 10_000)
        let hundredThousand = try await framesMilliseconds(nodeCount: 100_000)
        XCTAssertLessThan(hundredThousand, tenThousand * 3 + 3,
                          "Ten times the nodes cost the frame no more than a few milliseconds: \(hundredThousand) ms against \(tenThousand) ms.")
        XCTAssertLessThan(hundredThousand, 50, "A frame of 100,000 nodes, drawn from its picture, fits a few frames even in a Debug build.")
    }

    /// The median main-thread time of drawing a graph of this many nodes, once its picture is painted,
    /// while the view pans; the model and the renderer as `GraphCanvas` uses them.
    private func framesMilliseconds(nodeCount: Int) async throws -> Double {
        let spread = Self.spreadGraph(nodeCount: nodeCount)
        let model = GraphCanvasModel()
        let previousPositions = Dictionary(uniqueKeysWithValues: zip(spread.graph.nodes.map(\.id), spread.positions))
        await model.load(spread.graph, forces: GraphLayout.Forces(), previousPositions: previousPositions, groupIndexByIdentifier: [:])
        model.stop()
        XCTAssertTrue(model.drawsNodesAsPicture)
        let size = CGSize(width: 834, height: 1210)
        var viewport = try XCTUnwrap(model.fittingViewport(in: size, display: GraphDisplayOptions(), alwaysShowsNames: false))
        let emphasis = GraphEmphasis(focusedIndex: nil, openIndex: 0, neighborIndexes: model.neighborIndexes)
        model.pictures.show(GraphPictureFrame(viewport: viewport, size: size, displayScale: 2,
                                              style: GraphPictureStyle(look: Self.look, emphasis: emphasis, environment: EnvironmentValues())))
        try await waitUntil("the picture is painted", timeoutSeconds: 60) { model.pictures.picture != nil }
        var frameMilliseconds: [Double] = []
        for _ in 0..<15 {
            viewport.move(by: SIMD2(6, 4))
            let shownViewport = viewport
            let renderer = ImageRenderer(content: Canvas { context, canvasSize in
                let start = ContinuousClock.now
                GraphCanvasRenderer(model: model, viewport: shownViewport, emphasis: emphasis, look: Self.look).draw(in: &context, size: canvasSize)
                let elapsed = start.duration(to: .now).components
                frameMilliseconds.append(Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15)
            }.frame(width: size.width, height: size.height))
            _ = renderer.cgImage
        }
        model.pictures.clear()
        XCTAssertEqual(frameMilliseconds.count, 15)
        return frameMilliseconds.sorted()[frameMilliseconds.count / 2]
    }

    // MARK: Helpers

    /// A graph of notes on a grid, each linked to the one before it in its row, as a settled
    /// layout keeps linked notes close; every twentieth node is a tag.
    private static func spreadGraph(nodeCount: Int) -> (graph: LinkGraph, positions: [SIMD2<Double>]) {
        let columnCount = Int(Double(nodeCount).squareRoot().rounded(.up))
        let spacing = 12.0
        let nodes = (0..<nodeCount).map { index in GraphNode(id: "Note \(index).md", kind: index % 20 == 0 ? .tag : .note) }
        let edges = (0..<nodeCount).filter { index in index % columnCount != 0 }.map { index in GraphEdge(source: nodes[index].id, target: nodes[index - 1].id) }
        let positions = (0..<nodeCount).map { index in SIMD2(Double(index % columnCount) * spacing, Double(index / columnCount) * spacing) }
        return (LinkGraph(nodes: nodes, edges: edges), positions)
    }

    private func request(of spread: (graph: LinkGraph, positions: [SIMD2<Double>]), size: CGSize) -> GraphPictureRequest {
        let count = spread.graph.nodes.count
        let viewport = GraphViewport.fitting(spread.positions, names: Array(repeating: GraphViewport.NameRoom(characterCount: 0, shownFromScale: 100), count: count),
                                             in: size) ?? GraphViewport()
        let columnCount = Int(Double(count).squareRoot().rounded(.up))
        let edges = (0..<count).filter { index in index % columnCount != 0 }.map { index in (source: index, target: index - 1) }
        return request(nodes: spread.graph.nodes, positions: spread.positions,
                       emphasis: GraphEmphasis(focusedIndex: nil, openIndex: 0, neighborIndexes: []), edges: edges, viewport: viewport, size: size)
    }

    private func request(nodes: [GraphNode], positions: [SIMD2<Double>], emphasis: GraphEmphasis, edges: [(source: Int, target: Int)] = [],
                         viewport: GraphViewport = GraphViewport(), size: CGSize = GraphNodePictureTests.viewSize) -> GraphPictureRequest {
        let frame = GraphPictureFrame(viewport: viewport, size: size, displayScale: 2,
                                      style: GraphPictureStyle(look: Self.look, emphasis: emphasis, environment: EnvironmentValues()))
        var focusedNeighbors: Set<Int> = []
        if let focusedIndex = emphasis.focusedIndex {
            focusedNeighbors = Set(edges.compactMap { edge in
                edge.source == focusedIndex ? edge.target : edge.target == focusedIndex ? edge.source : nil
            })
        }
        return GraphPictureRequest(frame: frame, positions: positions, radii: Array(repeating: 6, count: nodes.count), nodes: nodes,
                                   groupIndexes: Array(repeating: nil, count: nodes.count), edgeIndexes: edges, focusedNeighborIndexes: focusedNeighbors)
    }

    /// The picture's pixel under a point of the view, as straight (not premultiplied) sRGB.
    private func pixel(of picture: GraphNodePicture, at point: CGPoint) -> (red: Double, green: Double, blue: Double, alpha: Double) {
        var bytes = [UInt8](repeating: 0, count: 4)
        let scale = picture.frame.displayScale
        bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            // The pixel at ((point + margin) × scale) from the top lands on the context's one pixel.
            let imageHeight = Double(picture.image.height), margin = GraphNodePicture.marginPoints
            context.draw(picture.image, in: CGRect(x: -(point.x + margin) * scale, y: (point.y + margin) * scale - imageHeight + 1,
                                                   width: Double(picture.image.width), height: imageHeight))
        }
        let alpha = Double(bytes[3]) / 255
        guard alpha > 0 else { return (0, 0, 0, 0) }
        return (Double(bytes[0]) / 255 / alpha, Double(bytes[1]) / 255 / alpha, Double(bytes[2]) / 255 / alpha, alpha)
    }

    private func alpha(of picture: GraphNodePicture, at point: CGPoint) -> Double { pixel(of: picture, at: point).alpha }

    private func assertColor(of picture: GraphNodePicture, at point: CGPoint, is color: ThemeColor, file: StaticString = #filePath, line: UInt = #line) {
        let painted = pixel(of: picture, at: point)
        XCTAssertEqual(painted.alpha, 1, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(painted.red, color.red, accuracy: 0.02, file: file, line: line)
        XCTAssertEqual(painted.green, color.green, accuracy: 0.02, file: file, line: line)
        XCTAssertEqual(painted.blue, color.blue, accuracy: 0.02, file: file, line: line)
    }
}
