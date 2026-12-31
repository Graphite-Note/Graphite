/**
 * File: RecordingPreview.swift
 * ----------------------------
 * Layer: UI
 * Description: The camera's picture that floats over the documents while a video is recorded: where it lies and how
 *              large it is, the drag that throws it to a corner on iPhone and iPad, and the layer showing its frames.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
import AVFoundation
import GraphiteCore
import GraphiteApple

// MARK: Camera preview

/// The camera's picture while a video is recorded, floating over the documents: it can be
/// dragged (thrown to a corner on iPhone and iPad), resized from its corner, and hidden. The recording does not depend on it.
struct RecordingPreviewOverlay: View {
    @Bindable var workspace: WorkspaceModel
    /// Where the preview's middle is, as fractions of the space it floats in, so it keeps
    /// its place when the window changes size.
    @State private var position = UnitPoint(x: 1, y: 1)
    @State private var width = RecordingPreviewLayout.defaultWidth
    /// Where the preview's middle is while it is dragged, which may be a little past an edge.
    @State private var draggedCenter: CGPoint?
    /// Where the preview is drawn, which during a throw is between where it was let go and its corner.
    @State private var drawnCenter = DrawnCenter()
    @State private var centerWhenDragBegan = DragStartValue<CGPoint>()
    @State private var widthWhenResizeBegan = DragStartValue<CGFloat>()
    /// Counts the times the preview was sent to a corner, which the finger feels.
    @State private var cornerCount = 0

    private var controller: RecordingController { workspace.recording }

    /// A finger throws the preview to a corner, as Picture in Picture does; the Mac's pointer puts it where it is let go.
    private static var settlesInCorners: Bool {
        #if os(macOS)
        false
        #else
        true
        #endif
    }

    var body: some View {
        GeometryReader { geometry in
            let isShown = RecordingPreviewLayout.isShown(kind: controller.kind, state: controller.state, showsPreview: workspace.showsRecordingPreview)
            ZStack {
                if isShown {
                    let size = RecordingPreviewLayout.size(width: width, aspectRatio: controller.videoAspectRatio, in: geometry.size)
                    let restingCenter = RecordingPreviewLayout.center(at: position, size: size, in: geometry.size)
                    panel(size: size)
                        .dragCursor(centerWhenDragBegan.isDragging ? .closedHand : .openHand)
                        .modifier(PositionTelling(center: draggedCenter ?? restingCenter, drawnCenter: drawnCenter))
                        .dragThatAlwaysEnds(minimumDistance: 2, coordinateSpace: .named(RecordingPreviewLayout.coordinateSpaceName), changed: { drag in
                            let shown = draggedCenter ?? drawnCenter.point ?? restingCenter
                            let start = centerWhenDragBegan.value(ofDragFrom: drag.startLocation, shownValue: shown)
                            let center = RecordingPreviewLayout.draggedCenter(from: start, by: drag.translation, size: size, in: geometry.size,
                                                                              rubberBands: Self.settlesInCorners)
                            draggedCenter = center
                        }, ended: { drag in
                            letGo(velocity: drag?.velocity ?? .zero, size: size, in: geometry.size)
                        })
                        // Grows out of the corner the record control is in, and goes back into it.
                        .transition(GraphiteMotion.isReduced ? .opacity : .scale(scale: 0.3, anchor: .topTrailing).combined(with: .opacity))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .animation(GraphiteMotion.commandAnimation(for: .surface), value: isShown)
        }
        .coordinateSpace(.named(RecordingPreviewLayout.coordinateSpaceName))
        .sensoryFeedback(HapticMoment.snap.sensoryFeedback, trigger: cornerCount)
    }

    /// The finger lifted: the preview goes on to the corner it was heading for, at the speed it had.
    private func letGo(velocity: CGSize, size: CGSize, in container: CGSize) {
        centerWhenDragBegan.end()
        guard let center = draggedCenter else { return }
        guard Self.settlesInCorners else {
            position = RecordingPreviewLayout.position(ofCenter: center, size: size, in: container) ?? position
            draggedCenter = nil
            return
        }
        let speed = CGVector(dx: velocity.width, dy: velocity.height)
        let corner = RecordingPreviewLayout.corner(headingFrom: center, velocity: speed, in: container)
        let destination = RecordingPreviewLayout.center(at: corner, size: size, in: container)
        let relativeVelocity = GestureMotion.relativeVelocity(velocity: speed, from: center, to: destination)
        cornerCount += 1
        withAnimation(GraphiteMotion.thrown(relativeVelocity: relativeVelocity)) {
            position = corner
            draggedCenter = nil
        }
    }

    private func panel(size: CGSize) -> some View {
        ZStack {
            Color.black
            CameraPreviewView(controller: controller)
                // A front camera is shown as a mirror; the file is not mirrored.
                .scaleEffect(x: controller.camera == .front ? -1 : 1)
            // Not merely "not recording": a preview on its way out after Stop would otherwise flash Paused.
            if controller.state.canResume {
                Color.black.opacity(0.55)
                Label("Paused", systemImage: "pause.fill").font(.callout.weight(.semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.25)))
        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        .overlay(alignment: .topLeading) { recordingStatus }
        .overlay(alignment: .topTrailing) {
            Button("Hide Camera Preview", systemImage: "xmark") { workspace.showsRecordingPreview = false }
                .labelStyle(.iconOnly).font(.caption.weight(.bold)).foregroundStyle(.white)
                .frame(width: 28, height: 28).background(.black.opacity(0.5), in: Circle())
                .contentShape(Circle().inset(by: -8))
                .buttonStyle(.plain)
                .padding(6)
                .help("Hide the preview. The recording goes on.")
        }
        .overlay(alignment: resizesFromLeadingEdge ? .bottomLeading : .bottomTrailing) { resizeHandle }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Camera preview")
        .accessibilityIdentifier("recordingPreview")
    }

    private var recordingStatus: some View {
        HStack(spacing: 5) {
            Circle().fill(controller.state.canResume ? Color.orange : Color.red).frame(width: 7, height: 7)
            RecordingElapsedTime(controller: controller)
        }
        .font(.caption.weight(.medium)).foregroundStyle(.white)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.black.opacity(0.5), in: Capsule())
        .padding(6)
        .accessibilityElement(children: .combine)
    }

    /// The handle is on the side that faces into the window: in a corner the other side has no room to be dragged into.
    private var resizesFromLeadingEdge: Bool { position.x > 0.5 }

    private var resizeHandle: some View {
        Image(systemName: resizesFromLeadingEdge ? "arrow.up.right.and.arrow.down.left" : "arrow.up.left.and.arrow.down.right")
            .font(.caption.weight(.bold)).foregroundStyle(.white)
            .frame(width: 28, height: 28).background(.black.opacity(0.5), in: Circle())
            .contentShape(Circle().inset(by: -8))
            .dragCursor(resizesFromLeadingEdge ? .bottomLeadingResize : .bottomTrailingResize)
            .padding(6)
            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(RecordingPreviewLayout.coordinateSpaceName))
                .onChanged { drag in
                    let startWidth = widthWhenResizeBegan.value(ofDragFrom: drag.startLocation, shownValue: width)
                    width = RecordingPreviewLayout.width(startingAt: startWidth, draggedBy: drag.translation.width, fromLeadingEdge: resizesFromLeadingEdge)
                }
                .onEnded { _ in widthWhenResizeBegan.end() })
            .accessibilityLabel("Resize camera preview")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: width = RecordingPreviewLayout.clampedWidth(width + RecordingPreviewLayout.accessibilityWidthStep)
                case .decrement: width = RecordingPreviewLayout.clampedWidth(width - RecordingPreviewLayout.accessibilityWidthStep)
                @unknown default: break
                }
            }
    }
}

/// The last place the preview was drawn at; nothing observes it.
@MainActor
private final class DrawnCenter {
    var point: CGPoint?
}

/// Positions the preview and notes each place an animation draws it at.
private struct PositionTelling: ViewModifier, @MainActor Animatable {
    var center: CGPoint
    let drawnCenter: DrawnCenter

    var animatableData: CGPoint.AnimatableData {
        get { center.animatableData }
        set { center.animatableData = newValue }
    }

    func body(content: Content) -> some View {
        drawnCenter.point = center
        return content.position(center)
    }
}

/// Where the camera preview is and how large, kept apart from its view.
enum RecordingPreviewLayout {
    static let coordinateSpaceName = "RecordingPreview"
    static let defaultWidth: CGFloat = 240
    static let minimumWidth: CGFloat = 140
    static let maximumWidth: CGFloat = 640
    static let accessibilityWidthStep: CGFloat = 60
    /// Kept between the preview and the edges of the space it floats in.
    static let margin: CGFloat = 16
    /// The picture's shape until the camera's first frame tells it.
    static let defaultAspectRatio = 16.0 / 9.0

    static func isShown(kind: RecordingKind, state: RecordingState, showsPreview: Bool) -> Bool {
        kind == .video && showsPreview && state.canStop
    }

    static func clampedWidth(_ width: CGFloat) -> CGFloat {
        min(max(width, minimumWidth), maximumWidth)
    }

    /// The width after a resize handle that began at `startWidth` moved `translation` sideways.
    static func width(startingAt startWidth: CGFloat, draggedBy translation: CGFloat, fromLeadingEdge: Bool) -> CGFloat {
        clampedWidth(startWidth + (fromLeadingEdge ? -translation : translation))
    }

    /// The preview's size: the chosen width in the camera's shape, made smaller where the
    /// space has no room for it.
    static func size(width: CGFloat, aspectRatio: Double?, in container: CGSize) -> CGSize {
        let aspectRatio = CGFloat(aspectRatio.flatMap { ratio in ratio > 0 ? ratio : nil } ?? defaultAspectRatio)
        let availableWidth = max(container.width - 2 * margin, 1), availableHeight = max(container.height - 2 * margin, 1)
        let fittedWidth = min(clampedWidth(width), availableWidth, availableHeight * aspectRatio)
        return CGSize(width: fittedWidth, height: fittedWidth / aspectRatio)
    }

    /// The middle of a preview of `size` at `position`, which is (0, 0) in the top leading
    /// corner of the space and (1, 1) in the bottom trailing one, inside the margin.
    static func center(at position: UnitPoint, size: CGSize, in container: CGSize) -> CGPoint {
        let horizontalRoom = max(container.width - size.width - 2 * margin, 0), verticalRoom = max(container.height - size.height - 2 * margin, 0)
        return CGPoint(x: margin + size.width / 2 + horizontalRoom * min(max(position.x, 0), 1),
                       y: margin + size.height / 2 + verticalRoom * min(max(position.y, 0), 1))
    }

    /// How far past an edge a dragged preview can be pulled, in points.
    static let rubberBandCeiling: CGFloat = 48

    /// The middle of a preview that began a drag at `start` and was moved by `translation`: past the margins it follows
    /// less and less where `rubberBands`, and stops at them otherwise.
    static func draggedCenter(from start: CGPoint, by translation: CGSize, size: CGSize, in container: CGSize, rubberBands: Bool) -> CGPoint {
        func held(_ coordinate: CGFloat, halfLength: CGFloat, containerLength: CGFloat) -> CGFloat {
            let lower = margin + halfLength, upper = max(containerLength - margin - halfLength, lower)
            guard rubberBands else { return min(max(coordinate, lower), upper) }
            return CGFloat(GestureMotion.rubberBanded(Double(coordinate), lower: Double(lower), upper: Double(upper), ceiling: Double(rubberBandCeiling)))
        }
        return CGPoint(x: held(start.x + translation.width, halfLength: size.width / 2, containerLength: container.width),
                       y: held(start.y + translation.height, halfLength: size.height / 2, containerLength: container.height))
    }

    /// The position whose middle is nearest `center`; nil when the preview fills the space both ways.
    static func position(ofCenter center: CGPoint, size: CGSize, in container: CGSize) -> UnitPoint? {
        let horizontalRoom = container.width - size.width - 2 * margin, verticalRoom = container.height - size.height - 2 * margin
        guard horizontalRoom > 0 || verticalRoom > 0 else { return nil }
        return UnitPoint(x: horizontalRoom > 0 ? min(max((center.x - margin - size.width / 2) / horizontalRoom, 0), 1) : 1,
                         y: verticalRoom > 0 ? min(max((center.y - margin - size.height / 2) / verticalRoom, 0), 1) : 1)
    }

    /// The corner a preview let go at `center` with `velocity`, in points a second, is heading for.
    static func corner(headingFrom center: CGPoint, velocity: CGVector, in container: CGSize) -> UnitPoint {
        let end = GestureMotion.projectedPoint(from: center, velocity: velocity)
        return UnitPoint(x: end.x < container.width / 2 ? 0 : 1, y: end.y < container.height / 2 ? 0 : 1)
    }
}

/// Shows the frames of the video being recorded. The layer's renderer is given to the
/// recording while the view is on screen.
#if canImport(UIKit)
private struct CameraPreviewView: UIViewRepresentable {
    let controller: RecordingController

    func makeCoordinator() -> CameraPreviewCoordinator { CameraPreviewCoordinator(controller: controller) }

    func makeUIView(context: Context) -> CameraPreviewLayerView {
        let view = CameraPreviewLayerView()
        if let displayLayer = view.layer as? AVSampleBufferDisplayLayer { context.coordinator.show(in: displayLayer) }
        return view
    }

    func updateUIView(_ view: CameraPreviewLayerView, context: Context) {}

    static func dismantleUIView(_ view: CameraPreviewLayerView, coordinator: CameraPreviewCoordinator) {
        coordinator.stopShowing()
    }
}

/// A view whose layer shows the camera's frames.
final class CameraPreviewLayerView: UIView {
    override static var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
}
#else
private struct CameraPreviewView: NSViewRepresentable {
    let controller: RecordingController

    func makeCoordinator() -> CameraPreviewCoordinator { CameraPreviewCoordinator(controller: controller) }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let displayLayer = AVSampleBufferDisplayLayer()
        view.layer = displayLayer
        view.wantsLayer = true
        context.coordinator.show(in: displayLayer)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: CameraPreviewCoordinator) {
        coordinator.stopShowing()
    }
}
#endif

/// Gives a preview layer's renderer to the recording, and takes it back when the view goes.
@MainActor
private final class CameraPreviewCoordinator {
    private let controller: RecordingController
    private var renderer: AVSampleBufferVideoRenderer?

    init(controller: RecordingController) {
        self.controller = controller
    }

    func show(in displayLayer: AVSampleBufferDisplayLayer) {
        displayLayer.videoGravity = .resizeAspect
        renderer = displayLayer.sampleBufferRenderer
        controller.showPreview(in: displayLayer.sampleBufferRenderer)
    }

    func stopShowing() {
        // A newer preview may already show the camera; it keeps it.
        if let renderer { controller.stopShowingPreview(in: renderer) }
        renderer = nil
    }
}
