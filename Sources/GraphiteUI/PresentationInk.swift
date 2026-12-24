/**
 * File: PresentationInk.swift
 * ---------------------------
 * Layer: UI
 * Description: The ink written on a note's slides during a talk, by slide, and what is kept of it when the
 *              presentation ends and the person asked for it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import CoreGraphics
import Foundation
import GraphiteCore

/// A line of fading ink: its points, its width at each, and its colour.
struct PresentationInkStroke: Equatable {
    var points: [CGPoint]
    var widths: [CGFloat]
    let color: PresentationInkColor
}

/// The ink written on each slide so far, by the slide's index, in the slide's points. It fades on the slide a moment after each lift and is held here
/// until the presentation ends, so the person can ask for it after it was written. The laser is never in it.
struct PresentationInk {
    struct SlideInk: Equatable {
        var strokes: [PresentationInkStroke]
        /// How wide the slide is in the points of the strokes: an upright screen's slide is narrower.
        var slideWidth: CGFloat
    }

    private(set) var inkBySlide: [Int: SlideInk] = [:]
    /// The slide the line being drawn is on, and what brings the line's points to the width that slide's ink is held in, which
    /// changes as the screen is turned; nil between lines.
    private var lineBeingDrawn: (slideIndex: Int, scale: CGFloat)?

    var isEmpty: Bool { inkBySlide.isEmpty }

    mutating func beginStroke(at point: CGPoint, width: CGFloat, color: PresentationInkColor, onSlideAt slideIndex: Int, slideWidth: CGFloat) {
        let heldWidth = inkBySlide[slideIndex]?.slideWidth ?? slideWidth
        let scale = slideWidth > 0 ? heldWidth / slideWidth : 1
        lineBeingDrawn = (slideIndex, scale)
        inkBySlide[slideIndex, default: SlideInk(strokes: [], slideWidth: heldWidth)].strokes
            .append(PresentationInkStroke(points: [CGPoint(x: point.x * scale, y: point.y * scale)], widths: [width * scale], color: color))
    }

    mutating func extendStroke(to point: CGPoint, width: CGFloat) {
        guard let (slideIndex, scale) = lineBeingDrawn, let lastStroke = inkBySlide[slideIndex]?.strokes.indices.last else { return }
        inkBySlide[slideIndex]?.strokes[lastStroke].points.append(CGPoint(x: point.x * scale, y: point.y * scale))
        inkBySlide[slideIndex]?.strokes[lastStroke].widths.append(width * scale)
    }

    mutating func endStroke() { lineBeingDrawn = nil }
}

/// The ink of a talk to keep in its note, one drawing for each slide written on.
struct KeptPresentationInk {
    struct Slide {
        /// The slide's number in the talk, from 1.
        let number: Int
        /// Where the slide's text is in `noteText`.
        let noteRange: NSRange
        let ink: PresentationInk.SlideInk
    }

    let notePath: VaultPath
    /// The note as it was presented.
    let noteText: String
    /// In the order of the talk.
    var slides: [Slide]
}

/// Ink of a talk that could not be saved, which the person can try again before it is gone.
struct UnkeptPresentationInk {
    let ink: KeptPresentationInk
    let message: String
}
