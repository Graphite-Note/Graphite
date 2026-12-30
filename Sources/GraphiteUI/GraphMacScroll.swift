/**
 * File: GraphMacScroll.swift
 * --------------------------
 * Layer: UI
 * Description: Scrolling over the graph on the Mac: a mouse's wheel zooms around the pointer, two fingers on a trackpad
 *              move the graph, and with ⌘ held they zoom it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

/// One scroll over the graph. Pure values.
struct GraphMacScroll: Equatable {
    /// Where the pointer is, from the graph's top-left corner.
    let location: CGPoint
    let deltaX: CGFloat
    let deltaY: CGFloat
    /// A trackpad's scroll, in points; a wheel's comes in lines.
    let hasPreciseDeltas: Bool
    let holdsCommand: Bool
    /// Where a trackpad's scroll is; nil for a wheel's.
    var step: TrackpadScrollStep? = nil
    /// The time since the scroll before.
    var seconds: Double = 0

    /// Moves or zooms `viewport` by the same steps as the canvas board does. A wheel zooms without ⌘, as it does over
    /// a map: a mouse moves the graph by dragging it and has no pinch. With Shift held macOS makes a wheel's turn a
    /// sideways one, which moves the graph sideways.
    func apply(to viewport: inout GraphViewport, in size: CGSize) {
        if holdsCommand || (!hasPreciseDeltas && deltaY != 0) {
            let factor = CanvasBoardScroll.zoomFactor(deltaY: deltaY, hasPreciseDeltas: hasPreciseDeltas)
            viewport.zoom(to: viewport.scale * factor, keepingInPlace: location, in: size)
        } else {
            let translation = CanvasBoardScroll.panTranslation(deltaX: deltaX, deltaY: deltaY, hasPreciseDeltas: hasPreciseDeltas)
            viewport.move(by: SIMD2(translation.width, translation.height))
        }
    }
}

/// Lies behind the graph and takes the scrolls made over it.
struct GraphMacScrollArea: NSViewRepresentable {
    let take: (GraphMacScroll) -> Void

    func makeNSView(context: Context) -> GraphMacScrollView {
        let view = GraphMacScrollView()
        view.take = take
        return view
    }

    func updateNSView(_ view: GraphMacScrollView, context: Context) { view.take = take }

    static func dismantleNSView(_ view: GraphMacScrollView, coordinator: ()) { view.stopWatchingScrolls() }
}

/// SwiftUI's canvas passes no scrolls on, so this view watches the window's, as the canvas board does. It takes no clicks.
final class GraphMacScrollView: NSView {
    var take: ((GraphMacScroll) -> Void)?
    private var scrollMonitor: Any?
    private var scrollGesture = MacScrollGesture()
    private var lastScrollSeconds: TimeInterval = 0

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopWatchingScrolls()
        guard window != nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.takeScroll(event) else { return event }
            return nil
        }
    }

    func stopWatchingScrolls() {
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
    }

    /// Takes a scroll made over the graph, with its momentum (`MacScrollGesture`); false leaves it to what is under the pointer, as a palette over the graph.
    func takeScroll(_ event: NSEvent) -> Bool {
        let isTaken = scrollGesture.takes(event) {
            event.window === window && bounds.contains(convert(event.locationInWindow, from: nil))
                && !OverlayScrollAreaView.covers(event.locationInWindow, of: window)
        }
        guard isTaken, let take, !isHiddenOrHasHiddenAncestor else { return false }
        let step = event.hasPreciseScrollingDeltas ? TrackpadScrollStep(phase: event.phase, momentumPhase: event.momentumPhase) : nil
        let seconds = event.timestamp - lastScrollSeconds
        lastScrollSeconds = event.timestamp
        // Fingers put on the trackpad or lifted from it are told as scrolls of nothing, which only a trackpad's pan asks about.
        if event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 || step != nil {
            take(GraphMacScroll(location: convert(scrollGesture.locationInWindow, from: nil), deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY,
                                hasPreciseDeltas: event.hasPreciseScrollingDeltas, holdsCommand: scrollGesture.holdsCommand,
                                step: step, seconds: seconds))
        }
        return true
    }
}
#endif
