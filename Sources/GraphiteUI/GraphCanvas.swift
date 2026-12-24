/**
 * File: GraphCanvas.swift
 * -----------------------
 * Layer: UI
 * Description: The graph view's canvas: draws the graph, follows its layout, and takes pans, pinches, drags, taps
 *              and the pointer's hover.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.22
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

/// A graph drawn with its links, as Obsidian's graph view: drag to move around, pinch to
/// zoom (a mouse's wheel zooms too), drag a node to move it, tap one to open it.
struct GraphCanvas: View {
    let graph: LinkGraph
    /// What the graph shows of the vault, which decides whether another graph is fitted afresh.
    let subject: GraphCanvasSubject
    /// The note shown in the editor, drawn in the accent color.
    var highlightedIdentifier: String?
    var forces = GraphLayout.Forces()
    var showsArrows = false
    /// Names beside every node rather than only when zoomed in; for small graphs.
    var alwaysShowsLabels = false
    var previousPositions: [String: SIMD2<Double>] = [:]
    let open: (GraphNode) -> Void
    /// Called when the view goes, with where the nodes were.
    var keepPositions: (([String: SIMD2<Double>]) -> Void)?
    /// Changing it shows the whole graph again.
    var fitRequest = 0
    /// A node to center on, as when the local graph opens the whole graph; a new request
    /// centers on its node again.
    var centerRequest: GraphCenterRequest?
    /// A tag chosen with a tap: it and its notes stay bright, and their names show, until it
    /// is chosen again or the person taps beside the nodes. The owner keeps it, so it stays
    /// when the graph's tab comes back to the front.
    var chosenTag: Binding<String?> = .constant(nil)
    /// The colors the vault's groups give its files.
    var groupColoring = GraphGroupColoring()
    /// The node size, link thickness and zoom from which names show.
    var display = GraphDisplayOptions()
    /// Where the view was left, which it starts from and keeps when it goes, so that it
    /// comes back at the same zoom and position; nil to fit the graph each time.
    var keptPlace: Binding<GraphCanvasPlace?> = .constant(nil)

    @State private var model = GraphCanvasModel()
    @State private var viewport = GraphViewport()
    @State private var gestureStartScale: Double?
    @State private var gestureStartViewport: GraphViewport?
    /// On the phone and the iPad a pan is pulled against a rubber band past the graph's edge and coasts on when the finger lets go
    /// (`PanGlide`); nil elsewhere, and between pans.
    @State private var panGlide: PanGlide?
    @State private var panGlideStartPosition = SIMD2<Double>.zero
    /// When the glide was last moved on, to measure the time between frames.
    @State private var lastGlideFrame: Date?
    @State private var draggedIdentifier: String?
    /// What the view keeps in sight while the layout settles. Once the person moves or
    /// zooms, the view no longer follows the layout.
    @State private var framing = GraphCanvasPlace.Framing.allNodes
    /// The last center request followed, kept with the place.
    @State private var servedCenterRequest: GraphCenterRequest?
    /// The subject of the graph shown last.
    @State private var shownSubject: GraphCanvasSubject?
    /// A touch this far outside a node still takes it.
    private static let nodeReachMarginPoints = 6.0
    /// A finger needs room: a touch this close to a small node's center takes it.
    private static let minimumFingerReachPoints = 22.0
    @Environment(\.accent) private var accent
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(paused: panGlide?.isMoving != true)) { timeline in
                Canvas { context, size in draw(in: &context, size: size) }
                    .onChange(of: timeline.date) { _, frame in advanceGlide(to: frame) }
                    .multilineTextAlignment(.center) // A long name's lines, under its node.
            }
                .contentShape(Rectangle())
                .dragThatAlwaysEnds(minimumDistance: 4, changed: { drag in continueDrag(drag, in: geometry.size) },
                                    ended: { drag in endDrag(velocity: drag?.velocity ?? .zero) })
                .simultaneousGesture(magnifyGesture(in: geometry.size))
                .onTapGesture { location in tap(at: location, in: geometry.size) }
                .onContinuousHover { phase in hover(phase, in: geometry.size) }
                #if os(macOS)
                .background {
                    GraphMacScrollArea { scroll in
                        framing = .free
                        scroll.apply(to: &viewport, in: geometry.size)
                    }
                }
                #endif
                .onChange(of: model.positions) { followLayout(in: geometry.size) }
                .onChange(of: geometry.size) { followLayout(in: geometry.size) }
                .onChange(of: fitRequest) {
                    framing = .allNodes
                    fit(in: geometry.size, animated: !GraphiteMotion.isReduced)
                }
                .onChange(of: centerRequest) { follow(centerRequest, in: geometry.size) }
                .onChange(of: pictureFrame(in: geometry.size), initial: true) { _, frame in showPicture(for: frame) }
        }
        .clipped()
        .overlay {
            if model.isCalming { ProgressView() }
        }
        .task(id: graph) { await show(graph) }
        .onChange(of: forces) { model.change(forces: forces) }
        .onChange(of: groupColoring) { model.colorNodes(by: groupColoring.groupIndexByIdentifier) }
        .onDisappear(perform: keepWhereTheGraphIs)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Graph of \(model.counts.summary)")
        .accessibilityChildren {
            ForEach(graph.nodes) { node in
                Button(node.title) { open(node) }
            }
        }
    }

    // MARK: Showing and keeping the graph

    /// Shows the graph's nodes: the first time from the place the graph was left at, after
    /// another filter or note, chosen while it was away too, all of them again, and after a change in the vault's files from
    /// where the view is; a center request not followed yet wins over all three.
    private func show(_ graph: LinkGraph) async {
        let isFirstLoad = model.graph.nodes.isEmpty
        let kept = (isFirstLoad ? keptPlace.wrappedValue : shownPlace)?.whenShownAgain(for: subject)
        shownSubject = subject
        let start = GraphCanvasPlace.starting(from: kept, centerRequest: centerRequest)
        viewport = start.viewport
        framing = start.framing
        servedCenterRequest = start.servedCenterRequest
        // The nodes shown now win over the places kept when the view last went (`GraphCanvasModel.load`).
        await model.load(graph, forces: forces, previousPositions: previousPositions, groupIndexByIdentifier: groupColoring.groupIndexByIdentifier)
    }

    /// Where the view is now, with what it shows there.
    private var shownPlace: GraphCanvasPlace {
        GraphCanvasPlace(viewport: viewport, framing: framing, servedCenterRequest: servedCenterRequest, subject: shownSubject)
    }

    /// Keeps where the nodes are and where the view is, for when the graph comes back.
    private func keepWhereTheGraphIs() {
        keepPositions?(model.positionsByIdentifier)
        keptPlace.wrappedValue = shownPlace
        model.stop()
        // The picture is painted again when the graph is shown again (`show(_:)` loads it).
        model.pictures.clear()
    }

    private func follow(_ centerRequest: GraphCenterRequest?, in size: CGSize) {
        guard let centerRequest else { return }
        framing = .node(centerRequest.identifier)
        servedCenterRequest = centerRequest
        center(on: centerRequest.identifier, in: size, animated: !GraphiteMotion.isReduced)
    }

    // MARK: Drawing

    /// The node the drag or hover is on, else the chosen tag, whose links stand out.
    private var focusedIndex: Int? {
        draggedIdentifier.flatMap(model.index(of:)) ?? model.hoveredIndex ?? chosenTag.wrappedValue.flatMap(model.index(of:))
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        GraphCanvasRenderer(model: model, viewport: viewport, emphasis: emphasis, look: look(in: context.environment)).draw(in: &context, size: size)
    }

    private var emphasis: GraphEmphasis {
        GraphEmphasis(focusedIndex: focusedIndex, openIndex: highlightedIdentifier.flatMap(model.index(of:)), neighborIndexes: model.neighborIndexes)
    }

    private func look(in environment: EnvironmentValues) -> GraphCanvasLook {
        GraphCanvasLook(display: display, palette: palette(in: environment), accent: accent, groupColoring: groupColoring,
                        showsArrows: showsArrows, alwaysShowsNames: alwaysShowsLabels)
    }

    private func showPicture(for frame: GraphPictureFrame?) {
        if let frame { model.pictures.show(frame) }
    }

    /// What the picture of a very large graph is painted for, as the view and its style are now;
    /// nil for a graph drawn node by node. Reading the picture here also redraws the canvas when one lands.
    private func pictureFrame(in size: CGSize) -> GraphPictureFrame? {
        guard model.drawsNodesAsPicture else { return nil }
        // Read in the body so the canvas is drawn again when a new picture lands.
        _ = model.pictures.picture
        var environment = EnvironmentValues()
        environment.colorScheme = colorScheme
        return GraphPictureFrame(viewport: viewport, size: size, displayScale: displayScale,
                                 style: GraphPictureStyle(look: look(in: environment), emphasis: emphasis, environment: environment))
    }

    /// The graph's colors for this appearance, against the accent as it is drawn here.
    private func palette(in environment: EnvironmentValues) -> GraphPalette {
        let resolvedAccent = accent.resolve(in: environment)
        let accentColor = ThemeColor(red: Double(resolvedAccent.red), green: Double(resolvedAccent.green), blue: Double(resolvedAccent.blue))
        return GraphPalette(appearance: colorScheme == .dark ? .dark : .light, accent: accentColor)
    }

    // MARK: Interaction

    private func hover(_ phase: HoverPhase, in size: CGSize) {
        let hoveredIndex: Int? = switch phase {
        case .active(let location): nodeIndex(at: location, in: size)
        case .ended: nil
        }
        // Set only when it changes, so the pointer's moves over one node do not draw the graph again.
        if model.hoveredIndex != hoveredIndex { model.hoveredIndex = hoveredIndex }
    }

    private func tap(at location: CGPoint, in size: CGSize) {
        switch model.tap(nodeAt: nodeIndex(at: location, in: size), chosenTag: chosenTag.wrappedValue) {
        case .open(let node): open(node)
        case .choose(let tag): chosenTag.wrappedValue = tag
        }
    }

    private func nodeIndex(at location: CGPoint, in size: CGSize) -> Int? {
        var best: (index: Int, distance: Double)?
        for index in model.positions.indices where index < model.radii.count {
            let point = viewport.screenPoint(model.positions[index], in: size)
            let distance = hypot(point.x - location.x, point.y - location.y)
            let reach = max(model.screenRadius(ofNodeAt: index, in: viewport, display: display) + Self.nodeReachMarginPoints, Self.minimumFingerReachPoints)
            if distance <= reach, distance < (best?.distance ?? .infinity) { best = (index, distance) }
        }
        return best?.index
    }

    /// Moves the node the drag began on, or else the view.
    private func continueDrag(_ drag: DragGesture.Value, in size: CGSize) {
        if draggedIdentifier == nil, gestureStartViewport == nil {
            framing = .free // Fitting while dragging would move the graph under the finger.
            if let index = nodeIndex(at: drag.startLocation, in: size) {
                draggedIdentifier = model.graph.nodes[index].id
                panGlide = nil
            } else {
                gestureStartViewport = viewport
                beginGlidingPan(in: size)
            }
        }
        if let draggedIdentifier {
            model.pin(draggedIdentifier, at: viewport.graphPosition(drag.location, in: size))
        } else if var glide = panGlide {
            glide.drag(to: panGlideStartPosition + SIMD2(drag.translation.width, drag.translation.height))
            panGlide = glide
            showGlidePosition(glide)
        } else if let gestureStartViewport {
            var moved = gestureStartViewport
            moved.move(by: SIMD2(drag.translation.width, drag.translation.height))
            viewport = moved
        }
    }

    private func endDrag(velocity: CGSize) {
        if let draggedIdentifier { model.unpin(draggedIdentifier) }
        if var glide = panGlide, draggedIdentifier == nil { releaseGlidingPan(&glide, velocity: velocity) }
        draggedIdentifier = nil
        gestureStartViewport = nil
    }

    // MARK: Gliding pans (the phone and the iPad)

    /// A finger's pans glide: the view is held by a rubber band past the graph's edge and coasts at the finger's speed.
    private var glidesPans: Bool { SettingsDevice.current != .mac }

    /// Takes hold of the board where the finger found it: still, or coasting, where it carries on from.
    private func beginGlidingPan(in size: CGSize) {
        guard glidesPans else { return }
        if var coasting = panGlide {
            // The finger caught the board while it coasted or sprang back.
            coasting.hold()
            panGlide = coasting
            panGlideStartPosition = coasting.position
            return
        }
        var glide = PanGlide(position: viewport.offset, lower: .init(repeating: -.infinity), upper: .init(repeating: .infinity))
        if let bounds = model.contentBounds() {
            let horizontal = PanGlide.range(contentLower: bounds.lower.x, contentUpper: bounds.upper.x, scale: viewport.scale, viewLength: size.width)
            let vertical = PanGlide.range(contentLower: bounds.lower.y, contentUpper: bounds.upper.y, scale: viewport.scale, viewLength: size.height)
            // The view's origin sits at the middle of the view: the offset is measured from there.
            glide = PanGlide(position: viewport.offset,
                             lower: SIMD2(horizontal.lowerBound - size.width / 2, vertical.lowerBound - size.height / 2),
                             upper: SIMD2(horizontal.upperBound - size.width / 2, vertical.upperBound - size.height / 2))
        }
        panGlide = glide
        panGlideStartPosition = glide.position
    }

    /// The finger let go: coast on, or go straight to the edge under Reduce Motion.
    private func releaseGlidingPan(_ glide: inout PanGlide, velocity: CGSize) {
        if GraphiteMotion.isReduced {
            glide.settleAtOnce()
            showGlidePosition(glide)
            panGlide = nil
            return
        }
        glide.release(velocity: SIMD2(velocity.width, velocity.height))
        lastGlideFrame = nil
        panGlide = glide
    }

    private func showGlidePosition(_ glide: PanGlide) {
        var moved = viewport
        moved.move(by: glide.shown - viewport.offset)
        viewport = moved
    }

    /// Moves a coasting pan on to the display's next frame.
    private func advanceGlide(to frame: Date) {
        guard var glide = panGlide, glide.isMoving else { return }
        defer { lastGlideFrame = frame }
        guard let lastGlideFrame else { return }
        glide.advance(by: min(frame.timeIntervalSince(lastGlideFrame), 0.05))
        showGlidePosition(glide)
        panGlide = glide.isMoving ? glide : nil
    }

    private func magnifyGesture(in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if gestureStartScale == nil {
                    gestureStartScale = viewport.scale
                    framing = .free
                    panGlide = nil
                }
                guard let startScale = gestureStartScale else { return }
                // Zooms around the fingers: the point under them stays put.
                viewport.zoom(to: startScale * value.magnification, keepingInPlace: value.startLocation, in: size)
            }
            .onEnded { _ in gestureStartScale = nil }
    }

    /// Keeps what the view follows in sight as the nodes move or the view changes size.
    private func followLayout(in size: CGSize) {
        switch framing {
        case .allNodes: fit(in: size, animated: false)
        case .node(let identifier): center(on: identifier, in: size, animated: false)
        case .free: break
        }
    }

    /// Puts a node in the middle, zoomed in far enough for names to show.
    private func center(on identifier: String, in size: CGSize, animated: Bool) {
        guard size.width > 0, size.height > 0, let index = model.index(of: identifier), model.positions.indices.contains(index) else { return }
        var centered = viewport
        centered.center(on: model.positions[index], zoomingInTo: display.nameScale(of: .note))
        show(centered, animated: animated)
    }

    /// Shows the whole graph, names included, at most a little larger than its natural size.
    private func fit(in size: CGSize, animated: Bool) {
        guard let fitted = model.fittingViewport(in: size, display: display, alwaysShowsNames: alwaysShowsLabels) else { return }
        show(fitted, animated: animated)
    }

    private func show(_ newViewport: GraphViewport, animated: Bool) {
        panGlide = nil
        if animated { withAnimation(GraphiteMotion.animation(for: .control)) { viewport = newViewport } } else { viewport = newViewport }
    }
}
