/**
 * File: SlideParts.swift
 * ----------------------
 * Layer: UI
 * Description: How a slide's blocks fit the column of its canvas: drawn smaller when a little taller than the
 *              column, and shown at full size a part at a time when taller still; and the shape of the canvas a
 *              slide is laid out on, 16 by 9 or the screen's own upright shape.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

import CoreGraphics

/// How a slide's blocks fit the column of its canvas (decision 3 of Docs/Present-a-note-todo.md). A slide that
/// fits at `minimumScale` of its size or more is drawn smaller to fit. A slide taller still is shown at full size
/// a part at a time, each a column high with a strip of the part before it at its top, and a move forward shows
/// its next part before the next slide. Nothing scrolls during a talk, and no text is drawn too small to read.
struct SlideParts: Equatable {
    /// The height of the slide's blocks at full size, in canvas points.
    let contentHeight: CGFloat
    /// The height of the column the blocks are shown in, in canvas points.
    let columnHeight: CGFloat

    /// The smallest share of its size a slide is drawn at to fit the column; a taller slide is shown in parts, so
    /// a note with no separator, one long slide, stays readable.
    static let minimumScale: CGFloat = 0.7
    /// How much of the part before, in the column's points, shows again at the top of a part, so a line cut at
    /// the foot of one part is read whole on the next.
    static let overlap: CGFloat = 64

    /// The share of its size the slide is drawn at: 1 when it fits the column or is shown in parts.
    var scale: CGFloat {
        guard contentHeight > columnHeight, contentHeight > 0, columnHeight > 0 else { return 1 }
        let fittingScale = columnHeight / contentHeight
        return fittingScale >= Self.minimumScale ? fittingScale : 1
    }

    /// The height of the blocks one part shows, at full size.
    private var shownHeight: CGFloat { columnHeight / scale }

    /// How far down the blocks each part starts after the one before, at full size.
    private var step: CGFloat { max(shownHeight - Self.overlap / scale, 1) }

    /// How many parts the slide is shown in: 1 when it fits the column, drawn smaller or not.
    var count: Int {
        let hiddenHeight = contentHeight - shownHeight
        guard hiddenHeight > 0.5 else { return 1 }
        return 1 + Int((hiddenHeight / step).rounded(.up))
    }

    /// Where `part` starts in the blocks, at full size, from their top. The last part ends at the blocks' foot.
    func offset(ofPart part: Int) -> CGFloat {
        let shownPart = min(max(part, 0), count - 1)
        return min(CGFloat(shownPart) * step, max(contentHeight - shownHeight, 0))
    }
}

/// The shape of the canvas a slide is laid out on.
enum SlideCanvasShape: Equatable {
    /// 16 by 9, the same on every screen, so the device and an external display show the same lines and the
    /// Pencil's marks land on the same words.
    case widescreen
    /// The screen's own shape when it is upright: the device showing the slide alone, with no other display to
    /// match, fills an upright iPhone or iPad instead of a strip across its middle.
    case fitsUprightScreen

    /// The canvas a slide is laid out on in `space`. An upright canvas is as wide as the 16 by 9 canvas is high,
    /// so its text is drawn at the size a 16 by 9 slide's is on the same screen turned sideways.
    func canvasSize(in space: CGSize) -> CGSize {
        let widescreen = NotePresentation.canvasSize
        guard self == .fitsUprightScreen, space.width > 0, space.height > space.width else { return widescreen }
        let width = widescreen.height
        return CGSize(width: width, height: (width * space.height / space.width).rounded())
    }
}
