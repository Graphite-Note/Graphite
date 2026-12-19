/**
 * File: GraphNodePicture.swift
 * ----------------------------
 * Layer: UI
 * Description: A very large graph's links and nodes painted into one bitmap of the view's size away from the main
 *              thread, so that each frame draws one picture instead of a path per node.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

import CoreGraphics
import SwiftUI
import GraphiteCore

/// The colors and sizes a graph's picture is painted with, resolved to plain values so they
/// can be handed to the painter off the main thread. The open note and the focused node are
/// not painted: the canvas draws them, in the accent, over the picture (with the focused
/// node's links), as they move with the finger.
struct GraphPictureStyle: Equatable, Sendable {
    var note: ThemeColor
    var attachment: ThemeColor
    var tag: ThemeColor
    var unresolved: ThemeColor
    var link: ThemeColor
    var dimmedLink: ThemeColor
    /// Each group's color, in the groups' order; nil for a group whose color is not known.
    var groupColors: [ThemeColor?]
    var nodeSizeMultiplier: Double
    var linkThicknessMultiplier: Double
    var showsArrows: Bool
    var focusedIndex: Int?
    var openIndex: Int?

    /// The style of `look` with `emphasis`; the groups' colors are resolved in `environment`.
    init(look: GraphCanvasLook, emphasis: GraphEmphasis, environment: EnvironmentValues) {
        note = look.palette.note
        attachment = look.palette.attachment
        tag = look.palette.tag
        unresolved = look.palette.unresolved
        link = look.palette.link
        dimmedLink = look.palette.dimmedLink
        groupColors = look.groupColoring.colors.map { color in
            color.map { color in
                let resolved = color.resolve(in: environment)
                return ThemeColor(red: Double(resolved.red), green: Double(resolved.green), blue: Double(resolved.blue), alpha: Double(resolved.opacity))
            }
        }
        nodeSizeMultiplier = look.display.nodeSizeMultiplier
        linkThicknessMultiplier = look.display.linkThicknessMultiplier
        showsArrows = look.showsArrows
        focusedIndex = emphasis.focusedIndex
        openIndex = emphasis.openIndex
    }

    /// The color of a node that is neither open nor focused: its group's, else its kind's.
    func color(of kind: GraphNode.Kind, groupIndex: Int?) -> ThemeColor {
        if let groupIndex, groupColors.indices.contains(groupIndex), let groupColor = groupColors[groupIndex] { return groupColor }
        switch kind {
        case .note: return note
        case .attachment: return attachment
        case .tag: return tag
        case .unresolved: return unresolved
        }
    }
}

/// What a picture shows: the view it is painted for and the style it is painted in. The
/// canvas hands the model a new one as the view moves or the style changes.
struct GraphPictureFrame: Equatable, Sendable {
    var viewport: GraphViewport
    var size: CGSize
    /// Pixels per point of the screen the picture is shown on.
    var displayScale: Double
    var style: GraphPictureStyle

    /// A pan within this many points of the frame a picture was painted for shows that picture
    /// moved, rather than painting another: its margin (`GraphNodePicture.marginPoints`) holds
    /// what slides in. Painting at each step of a pan took the cores the main thread draws with.
    static let panWithoutPaintingPoints = GraphNodePicture.marginPoints / 2

    /// Whether the picture painted for this frame still serves `other`: the same style, size and
    /// zoom, and moved by less than `panWithoutPaintingPoints`.
    func isServed(as other: GraphPictureFrame) -> Bool {
        let movement = viewport.offset - other.viewport.offset
        return style == other.style && size == other.size && displayScale == other.displayScale && viewport.scale == other.viewport.scale
            && abs(movement.x) < Self.panWithoutPaintingPoints && abs(movement.y) < Self.panWithoutPaintingPoints
    }
}

/// The graph's links and nodes painted for one frame. `CGImage` is immutable and safe to
/// share between threads, and nothing else is held, so the picture can be handed back to the main thread.
struct GraphNodePicture: @unchecked Sendable {
    let image: CGImage
    let frame: GraphPictureFrame

    /// The picture reaches this far beyond each edge of the view, so a short pan slides in what was painted.
    static let marginPoints = 96.0

    /// The bytes the picture keeps: its pixels, never more than the view's size and its margin at
    /// the screen's scale, whatever the number of nodes.
    var byteCount: Int { image.bytesPerRow * image.height }

    /// The part of the frame's view the picture covers, in the view's points: the view and its margin.
    static func paintedRect(for size: CGSize) -> CGRect {
        CGRect(origin: .zero, size: size).insetBy(dx: -marginPoints, dy: -marginPoints)
    }

    /// Where the picture goes in a view showing `viewport` at `size`: painted for its own
    /// viewport, it is moved and scaled as the layout's points it shows have moved since.
    func placement(for viewport: GraphViewport, in size: CGSize) -> (scale: Double, translation: CGPoint) {
        let scale = viewport.scale / frame.viewport.scale
        let origin = viewport.screenPoint(.zero, in: size), paintedOrigin = frame.viewport.screenPoint(.zero, in: frame.size)
        return (scale, CGPoint(x: origin.x - paintedOrigin.x * scale, y: origin.y - paintedOrigin.y * scale))
    }
}

/// Everything the painter needs, as plain values copied from the model on the main thread.
struct GraphPictureRequest: Sendable {
    let frame: GraphPictureFrame
    let positions: [SIMD2<Double>]
    let radii: [Double]
    let nodes: [GraphNode]
    let groupIndexes: [Int?]
    let edgeIndexes: [(source: Int, target: Int)]
    /// The focused node's neighbors, which keep their color while the others step back.
    let focusedNeighborIndexes: Set<Int>
}

/// Paints a graph's picture: the links, the arrows, then the nodes by color. Runs off the main
/// thread and keeps nothing but the bitmap it returns.
enum GraphPicturePainter {
    /// Links and arrows are stroked or filled this many at a time: CoreGraphics' rasterizer slows
    /// down with the number of edges a row of pixels crosses, so a path of thousands of links
    /// across the view took seconds, and a few dozen at a time keeps each row's edges few.
    static let linksPerPath = 64

    // The picture is painted with the renderer's opacities, sizes and margin, so it looks as the graph drawn path by path.
    private static let dimmedNodeOpacity = GraphCanvasRenderer.dimmedNodeOpacity
    private static let hollowNodeLinePoints = GraphCanvasRenderer.hollowNodeLinePoints
    private static let hollowNodeDashPoints = GraphCanvasRenderer.hollowNodeDashPoints
    private static let arrowOpacity = GraphCanvasRenderer.arrowOpacity
    private static let arrowLengthPoints = GraphCanvasRenderer.arrowLengthPoints
    private static let arrowHalfWidthRatio = GraphCanvasRenderer.arrowHalfWidthRatio
    private static let offScreenMarginPoints = GraphCanvasRenderer.offScreenMarginPoints

    static func paint(_ request: GraphPictureRequest) -> GraphNodePicture? {
        let frame = request.frame
        let painted = GraphNodePicture.paintedRect(for: frame.size)
        let pixelWidth = Int((painted.width * frame.displayScale).rounded(.up))
        let pixelHeight = Int((painted.height * frame.displayScale).rounded(.up))
        guard pixelWidth > 0, pixelHeight > 0, request.positions.count == request.radii.count, request.positions.count == request.nodes.count,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        // The view's points with the origin at its top left, as the canvas draws, the margin around it.
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: frame.displayScale, y: -frame.displayScale)
        context.translateBy(x: -painted.minX, y: -painted.minY)
        let points = request.positions.map { position in frame.viewport.screenPoint(position, in: frame.size) }
        let visible = painted.insetBy(dx: -offScreenMarginPoints, dy: -offScreenMarginPoints)
        paintLinks(request, points: points, visible: visible, in: context)
        if frame.style.showsArrows { paintArrows(request, points: points, visible: visible, in: context) }
        paintNodes(request, points: points, visible: visible, in: context)
        guard let image = context.makeImage() else { return nil }
        return GraphNodePicture(image: image, frame: frame)
    }

    private static func cgColor(_ color: ThemeColor, opacity: Double = 1) -> CGColor {
        CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha * opacity)
    }

    /// Whether the line between two points can cross the view: not when both lie beyond the same edge.
    private static func mayCross(_ visible: CGRect, from start: CGPoint, to end: CGPoint) -> Bool {
        !((start.x < visible.minX && end.x < visible.minX) || (start.x > visible.maxX && end.x > visible.maxX)
          || (start.y < visible.minY && end.y < visible.minY) || (start.y > visible.maxY && end.y > visible.maxY))
    }

    /// The links that are not the focused node's (the canvas draws those in the accent).
    private static func paintLinks(_ request: GraphPictureRequest, points: [CGPoint], visible: CGRect, in context: CGContext) {
        let style = request.frame.style
        context.setStrokeColor(cgColor(style.focusedIndex == nil ? style.link : style.dimmedLink))
        context.setLineWidth(request.frame.viewport.linkWidth(isFocused: false) * style.linkThicknessMultiplier)
        var linkCount = 0
        for edge in request.edgeIndexes where edge.source != style.focusedIndex && edge.target != style.focusedIndex {
            guard points.indices.contains(edge.source), points.indices.contains(edge.target) else { continue }
            let start = points[edge.source], end = points[edge.target]
            guard mayCross(visible, from: start, to: end) else { continue }
            context.move(to: start)
            context.addLine(to: end)
            linkCount += 1
            if linkCount == linksPerPath {
                context.strokePath()
                linkCount = 0
            }
        }
        if linkCount > 0 { context.strokePath() }
    }

    private static func paintArrows(_ request: GraphPictureRequest, points: [CGPoint], visible: CGRect, in context: CGContext) {
        let frame = request.frame
        context.setFillColor(cgColor(frame.style.note, opacity: arrowOpacity))
        let length = arrowLengthPoints, halfWidth = arrowLengthPoints * arrowHalfWidthRatio
        var arrowCount = 0
        for edge in request.edgeIndexes {
            guard points.indices.contains(edge.source), points.indices.contains(edge.target) else { continue }
            let start = points[edge.source], end = points[edge.target]
            let distance = hypot(end.x - start.x, end.y - start.y)
            guard distance > 1, visible.contains(end) else { continue }
            let direction = CGPoint(x: (end.x - start.x) / distance, y: (end.y - start.y) / distance)
            let targetRadius = frame.viewport.screenRadius(ofNodeRadius: request.radii[edge.target] * frame.style.nodeSizeMultiplier)
            let tip = CGPoint(x: end.x - direction.x * targetRadius, y: end.y - direction.y * targetRadius)
            context.move(to: tip)
            context.addLine(to: CGPoint(x: tip.x - direction.x * length - direction.y * halfWidth, y: tip.y - direction.y * length + direction.x * halfWidth))
            context.addLine(to: CGPoint(x: tip.x - direction.x * length + direction.y * halfWidth, y: tip.y - direction.y * length - direction.x * halfWidth))
            context.closePath()
            arrowCount += 1
            if arrowCount == linksPerPath {
                context.fillPath()
                arrowCount = 0
            }
        }
        if arrowCount > 0 { context.fillPath() }
    }

    /// The nodes, the ones that step back first so the bright ones lie over them, gathered by
    /// color so each color is set once. Each node is filled on its own: one path of thousands of
    /// nodes across the view took CoreGraphics' rasterizer seconds, as every row of pixels crossed
    /// the edges of all of them, where a small circle alone takes it microseconds.
    private static func paintNodes(_ request: GraphPictureRequest, points: [CGPoint], visible: CGRect, in context: CGContext) {
        let frame = request.frame, style = frame.style
        // A color is a kind's or a group's; its nodes are listed by number, the ones that step back
        // first, rather than looked up by color for each node.
        let kinds: [GraphNode.Kind] = [.note, .attachment, .tag, .unresolved]
        let colorCount = kinds.count + style.groupColors.count
        var indexesByColor = Array(repeating: [Int](), count: colorCount * 2)
        for (index, point) in points.enumerated() where index != style.focusedIndex && index != style.openIndex && visible.contains(point) {
            let kind = request.nodes[index].kind
            var colorNumber = kinds.firstIndex(of: kind) ?? 0
            if request.groupIndexes.indices.contains(index), let groupIndex = request.groupIndexes[index],
               style.groupColors.indices.contains(groupIndex), style.groupColors[groupIndex] != nil {
                colorNumber = kinds.count + groupIndex
            }
            let isDimmed = style.focusedIndex != nil && !request.focusedNeighborIndexes.contains(index)
            indexesByColor[(isDimmed ? 0 : colorCount) + colorNumber].append(index)
        }
        for (listNumber, indexes) in indexesByColor.enumerated() where !indexes.isEmpty {
            let isDimmed = listNumber < colorCount, colorNumber = listNumber % colorCount
            let kind = colorNumber < kinds.count ? kinds[colorNumber] : .note
            let themeColor = style.color(of: kind, groupIndex: colorNumber < kinds.count ? nil : colorNumber - kinds.count)
            let color = cgColor(themeColor, opacity: isDimmed ? dimmedNodeOpacity : 1)
            let isHollow = colorNumber < kinds.count && GraphPalette.isDrawnHollow(kind)
            if isHollow {
                context.setStrokeColor(color)
                context.setLineWidth(hollowNodeLinePoints)
                context.setLineDash(phase: 0, lengths: [hollowNodeDashPoints, hollowNodeDashPoints])
            } else {
                context.setFillColor(color)
            }
            for index in indexes {
                let radius = frame.viewport.screenRadius(ofNodeRadius: request.radii[index] * style.nodeSizeMultiplier)
                let circle = CGRect(x: points[index].x - radius, y: points[index].y - radius, width: radius * 2, height: radius * 2)
                if isHollow { context.strokeEllipse(in: circle) } else { context.fillEllipse(in: circle) }
            }
            if isHollow { context.setLineDash(phase: 0, lengths: []) }
        }
    }
}
