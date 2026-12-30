/**
 * File: PaneFlight.swift
 * ----------------------
 * Layer: UI
 * Description: A picture of something embedded in a note growing to fill its pane as the file opens there, as an
 *              attachment does in Mail and Files.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import CoreGraphics
#if canImport(UIKit)
import UIKit
#endif

enum PaneFlightGeometry {
    /// Where a picture drawn at `frame` lands in `pane`: as wide as the pane, its shape kept, from the pane's top, and
    /// no taller than the pane.
    static func destination(of frame: CGRect, in pane: CGRect) -> CGRect {
        guard frame.width > 0, frame.height > 0 else { return pane }
        return CGRect(x: pane.minX, y: pane.minY, width: pane.width,
                      height: min(pane.height, pane.width * frame.height / frame.width))
    }
}

#if canImport(UIKit)
/// The flight of one view's picture, taken where the view is before the note goes, and set off once the pane changes.
/// None under Reduce Motion.
@MainActor
struct PaneFlight {
    private let picture: UIView
    private let window: UIWindow
    private let destination: CGRect

    /// Takes the picture of `view` as it is on screen; its pane is the note's scroll view around it.
    init?(of view: UIView) {
        guard !GraphiteMotion.isReduced, let window = view.window else { return nil }
        var ancestor = view.superview
        while let current = ancestor, !(current is UIScrollView) { ancestor = current.superview }
        guard let pane = ancestor else { return nil }
        let frame = view.convert(view.bounds, to: window).intersection(window.bounds)
        guard frame.width >= 1, frame.height >= 1,
              let picture = window.resizableSnapshotView(from: frame, afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
        picture.frame = frame
        picture.isUserInteractionEnabled = false
        self.picture = picture
        self.window = window
        destination = PaneFlightGeometry.destination(of: frame, in: pane.convert(pane.bounds, to: window))
    }

    func takeOff() {
        window.addSubview(picture)
        let picture = picture, destination = destination
        GraphiteMotion.animate(GraphiteMotion.animation(for: .surface)) {
            picture.frame = destination
        } completion: {
            GraphiteMotion.animate(GraphiteMotion.animation(for: .control)) { picture.alpha = 0 } completion: { picture.removeFromSuperview() }
        }
    }
}
#endif
