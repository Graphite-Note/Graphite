/**
 * File: InkReplayPainter.swift
 * ----------------------------
 * Layer: UI
 * Description: Draws the pictures of writing a replay shows, away from the main actor.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CoreGraphics
import PencilKit
import GraphiteApple

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Draws the pictures a replay shows over the pages, one after the other and away from the main actor.
actor InkReplayPainter {
    /// The most pixels of a page's picture of its writing: 16 MB. A page zoomed in further shows it a little softer.
    static let maximumPixelCount: CGFloat = 4 * 1_048_576
    /// The dimmed picture under it needs less.
    static let maximumDimmedPixelCount: CGFloat = 2 * 1_048_576

    /// The pixels for each point of the page: as many as the screen shows, within a picture's bound.
    static func pixelsPerPoint(shownAt screenPixelsPerPoint: CGFloat, pageSize: CGSize, maximumPixelCount: CGFloat) -> CGFloat {
        let area = max(1, pageSize.width * pageSize.height)
        return max(0.1, min(screenPixelsPerPoint, (maximumPixelCount / area).squareRoot()))
    }

    /// The strokes at these places, over `region` of the page; nil where nothing is to be drawn.
    func picture(of ink: InkReplayPageInk, strokeIndices: [Int], region: CGRect, pixelsPerPoint: CGFloat) -> CGImage? {
        guard !strokeIndices.isEmpty, !region.isEmpty, !Task.isCancelled else { return nil }
        let drawing = PKDrawing(strokes: strokeIndices.map { strokeIndex in ink.strokes[strokeIndex] })
        var picture: CGImage?
        autoreleasepool {
            // A page is white paper in either appearance: PencilKit would draw black ink white in the dark one.
            #if canImport(UIKit)
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                picture = drawing.image(from: region, scale: pixelsPerPoint).cgImage
            }
            #else
            NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
                picture = drawing.image(from: region, scale: pixelsPerPoint).cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
            #endif
        }
        return picture
    }
}
