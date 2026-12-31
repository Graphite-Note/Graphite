/**
 * File: DrawingZoomSource.swift
 * -----------------------------
 * Layer: UI
 * Description: Where the drawing being opened is drawn in its note, so the drawing editor grows out of that place and
 *              returns into it, as Markup does in Photos and Notes. A drawing with no place on screen, as a new one,
 *              keeps the editor's slide.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit
import GraphiteCore

@MainActor
enum DrawingZoom {
    static let sourceIdentifier = "drawingZoomSource"

    /// The frame, in its window's coordinates, and the window's size, of the picture of `path` on screen: in the key window first, the picture
    /// nearest its middle when the note shows it twice. Nil when no window shows it.
    static func placeOnScreen(ofPictureAt path: VaultPath) -> (frame: CGRect, windowSize: CGSize)? {
        let windows = UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.flatMap(\.windows)
        for window in windows.sorted(by: { leftWindow, rightWindow in leftWindow.isKeyWindow && !rightWindow.isKeyWindow }) {
            let middle = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
            let frames = PictureAnchorView.shownAnchors(under: window, excluding: nil)
                .filter { anchor in anchor.path == path }
                .map { anchor in anchor.convert(anchor.bounds, to: nil) }
                .filter { frame in frame.intersects(window.bounds) }
            let nearest = frames.min { leftFrame, rightFrame in
                hypot(leftFrame.midX - middle.x, leftFrame.midY - middle.y) < hypot(rightFrame.midX - middle.x, rightFrame.midY - middle.y)
            }
            if let nearest { return (nearest, window.bounds.size) }
        }
        return nil
    }
}

/// An invisible view over the window where the open drawing is drawn in its note: the source the editor zooms out of. The
/// pictures themselves are inside UIKit-hosted blocks, where a SwiftUI namespace does not reach.
struct DrawingZoomSourceMarker: View {
    let drawing: DrawingBeingEdited
    let namespace: Namespace.ID

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            let frame = drawing.sourcePlace(inWindowOfSize: proxy.size)
            Color.clear
                .frame(width: max(frame.width, 1), height: max(frame.height, 1))
                .matchedTransitionSource(id: DrawingZoom.sourceIdentifier, in: namespace)
                .position(x: frame.midX - origin.x, y: frame.midY - origin.y)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// The zoom out of the drawing's place, or the cover's own slide. `zooms` must stay as it is while the editor is open
    /// (`DrawingBeingEdited.zoomsFromSource`).
    @ViewBuilder func zoomsOutOfDrawing(_ zooms: Bool, in namespace: Namespace.ID) -> some View {
        if zooms {
            navigationTransition(.zoom(sourceID: DrawingZoom.sourceIdentifier, in: namespace))
        } else {
            self
        }
    }
}
#endif
