/**
 * File: SlidePager.swift
 * ----------------------
 * Layer: UI
 * Description: The slide a screen of a presentation shows, coming in from the side it lies on: the next from the right,
 *              the one before from the left, under the finger while it is dragged. Under Reduce Motion it fades; on the
 *              Mac it is there at once.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// How far a finger has dragged the shown slide. A model of its own: it changes at every frame of a drag, and only what
/// moves reads it.
@MainActor @Observable
final class SlideDrag {
    /// The share of the slide's width it is moved by, to the right when positive.
    var share: CGFloat = 0
}

/// What a drag on a slide does, decided from plain numbers.
enum SlideDragMotion {
    /// How far the slide must be heading, as a share of its width, to turn.
    static let turnShare: CGFloat = 0.25
    /// A finger that moved less than this is no drag, however fast it was.
    static let minimumTranslation: CGFloat = 16
    /// The most a slide that cannot turn gives, as a share of its width.
    static let resistanceShare: CGFloat = 0.12

    /// The move of a drag that let go after `translation` points at `velocity` points per second, to the right when
    /// positive; nil when it springs back.
    static func move(translation: CGFloat, velocity: CGFloat, width: CGFloat) -> SlideMove? {
        guard width > 0, abs(translation) >= minimumTranslation else { return nil }
        let heading = translation + CGFloat(GestureMotion.projectedDistance(velocity: velocity, decelerationRate: 0.99))
        // A flick back toward where it started keeps the slide.
        guard abs(heading) >= width * turnShare, heading * translation > 0 else { return nil }
        return PresentationTouches.move(forSwipeDistance: translation)
    }

    /// How far the slide follows the finger: all the way when there is a slide to turn to, else a little and less the
    /// further it is pulled, as at the first and the last slide and within a tall one.
    static func followedShare(translation: CGFloat, width: CGFloat, turnsSlide: Bool) -> CGFloat {
        guard width > 0 else { return 0 }
        guard !turnsSlide else { return min(max(translation / width, -1), 1) }
        return CGFloat(GestureMotion.rubberBand(overshoot: translation, ceiling: width * resistanceShare)) / width
    }
}

/// Moves what it is on with the drag of the slide.
struct SlideDragOffset: ViewModifier {
    let drag: SlideDrag
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: GraphiteMotion.isReduced ? 0 : drag.share * width)
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { measuredWidth in width = measuredWidth }
    }
}

/// The shown slide of a presentation, with the slides before and after it just off the screen.
struct SlidePager: View {
    let presentation: NotePresentation
    var canvasShape = SlideCanvasShape.widescreen

    var body: some View {
        #if os(macOS)
        page(at: presentation.position.index)
        #else
        let shownIndex = presentation.position.index
        if GraphiteMotion.isReduced {
            ZStack {
                page(at: shownIndex)
                    .id(shownIndex)
                    .transition(.opacity)
            }
            .animation(GraphiteMotion.spring(for: .control), value: shownIndex)
        } else {
            GeometryReader { geometry in
                ZStack {
                    ForEach([shownIndex - 1, shownIndex, shownIndex + 1].filter { index in index == shownIndex || presentation.slides.indices.contains(index) },
                            id: \.self) { index in
                        page(at: index)
                            .offset(x: CGFloat(index - shownIndex) * geometry.size.width)
                            .accessibilityHidden(index != shownIndex)
                    }
                }
                .modifier(SlideDragOffset(drag: presentation.slideDrag))
            }
            .clipped()
            .animation(presentation.turnAnimation, value: shownIndex)
        }
        #endif
    }

    private func page(at index: Int) -> NoteSlideView {
        let shownIndex = presentation.position.index
        let isShown = index == shownIndex
        let recordParts: ((SlideParts) -> Void)? = isShown ? { [presentation] parts in presentation.record(parts, ofSlideAt: index) } : nil
        // The slide before is drawn at its last part, where a move back arrives.
        return NoteSlideView(content: presentation.slides.indices.contains(index) ? presentation.slides[index] : nil, root: presentation.root,
                             runsFromRightToLeft: presentation.runsFromRightToLeft, canvasShape: canvasShape, slideIndex: index,
                             part: isShown ? presentation.drawnPart : (index < shownIndex ? Int.max : 0),
                             partMoveCount: presentation.partMoveCount, recordParts: recordParts)
    }
}
