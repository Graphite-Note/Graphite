/**
 * File: PictureDismissDrag.swift
 * ------------------------------
 * Layer: UI
 * Description: How a picture follows a finger pulling it down to close the phone's picture viewer, when a release
 *              closes it, where a fitted picture sits and how the note scrolls to show a picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 28/12/2026
 */

import CoreGraphics

/// A picture pulled down to close it, as in Photos: it follows the finger down and sideways,
/// shrinks a little and lets the note show through as it goes. Pulled up, it follows less the
/// further the finger goes (`GestureMotion.rubberBanded`). A release closes it when the picture
/// was heading past `closeDistance` (`GestureMotion.projectedPoint`), so a quick flick closes it
/// as surely as a long pull, and a flick back up keeps it open.
struct PictureDismissDrag {
    /// The size of the viewer the picture is shown in, in points.
    let containerSize: CGSize

    /// How far up the picture follows a finger pulling it up, at most.
    static let upwardCeiling: CGFloat = 60
    /// How small the picture gets at the end of the pull, as a share of its size.
    static let smallestScale: CGFloat = 0.72
    /// How quickly the picture's motion is taken to slow down when the finger lets go: a scroll view's
    /// fast rate (`UIScrollView.DecelerationRate.fast`), so a slow drift at the end of a short pull
    /// does not close the viewer while a flick still does.
    static let decelerationRate = 0.99

    /// How far down the picture must be heading when the finger lets go for it to close.
    var closeDistance: CGFloat { max(containerSize.height * 0.12, 80) }

    /// How far down a pull reaches its end, where the note shows fully and the picture is smallest.
    private var fullPullDistance: CGFloat { max(containerSize.height * 0.45, 1) }

    /// Whether a pan moving at `velocity` starts a pull to close: downward, more down than sideways.
    static func beginsDismissal(velocity: CGVector) -> Bool {
        velocity.dy > 0 && abs(velocity.dy) > abs(velocity.dx)
    }

    /// Where the picture's centre is moved from its place, for a finger moved by `translation`.
    func pictureOffset(translation: CGPoint) -> CGPoint {
        let vertical = GestureMotion.rubberBanded(translation.y, lower: 0, upper: .greatestFiniteMagnitude, ceiling: Self.upwardCeiling)
        return CGPoint(x: translation.x, y: vertical)
    }

    /// How far the pull has gone, from 0 (where it started) to 1 (its end).
    func progress(translation: CGPoint) -> CGFloat {
        min(max(translation.y / fullPullDistance, 0), 1)
    }

    /// How much of the dark backdrop and the buttons is left: all of it at the start, none at the end.
    func backdropOpacity(translation: CGPoint) -> CGFloat {
        1 - progress(translation: translation)
    }

    /// How large the picture is drawn, as a share of its fitted size.
    func pictureScale(translation: CGPoint) -> CGFloat {
        1 - (1 - Self.smallestScale) * progress(translation: translation)
    }

    /// How much is left of the distance the picture was beside its place when the finger took it, for a swipe to it still
    /// settling: all at the start, so nothing jumps, and none once letting go closes it.
    func settlingShare(translation: CGPoint) -> CGFloat {
        min(max(1 - translation.y / closeDistance, 0), 1)
    }

    /// Whether the picture is pulled past the point where letting go closes it, where the haptic plays.
    func isPastCloseDistance(translation: CGPoint) -> Bool {
        translation.y > closeDistance
    }

    /// Whether letting go closes the viewer: where the picture was heading, not where it stopped.
    func closesOnRelease(translation: CGPoint, velocity: CGVector) -> Bool {
        GestureMotion.projectedPoint(from: translation, velocity: velocity, decelerationRate: Self.decelerationRate).y > closeDistance
    }
}

/// Where pictures are placed in the viewer and in the note.
enum PictureViewerGeometry {
    /// The room left around a fitted picture, as `ZoomingImageScrollView` leaves it.
    static let fittedMargin: CGFloat = 24

    /// The frame of a picture of `imageSize` fitted inside `bounds`, enlarged if smaller, centred.
    static func fittedFrame(imageSize: CGSize, in bounds: CGRect, margin: CGFloat = fittedMargin) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return CGRect(x: bounds.midX, y: bounds.midY, width: 0, height: 0) }
        let available = CGSize(width: max(bounds.width - 2 * margin, 1), height: max(bounds.height - 2 * margin, 1))
        let scale = min(available.width / imageSize.width, available.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// The vertical scroll offset that shows `frame` (in the content's coordinates) inside the visible
    /// part of a scroll view, moving as little as possible: unchanged when it already shows, its top
    /// at the visible top when it is above or taller than the visible part, its bottom at the visible
    /// bottom when it is below. `visibleTop` and `visibleBottom` are measured down from the offset,
    /// with the bars over the note and a margin left out.
    static func smallestScrollOffset(showing frame: CGRect, currentOffset: CGFloat, visibleTop: CGFloat, visibleBottom: CGFloat,
                                     minimumOffset: CGFloat, maximumOffset: CGFloat) -> CGFloat {
        let shownTop = currentOffset + visibleTop
        let shownBottom = currentOffset + visibleBottom
        var offset = currentOffset
        if frame.minY < shownTop || frame.height > visibleBottom - visibleTop {
            offset = frame.minY - visibleTop
        } else if frame.maxY > shownBottom {
            offset = frame.maxY - visibleBottom
        }
        return min(max(offset, minimumOffset), max(maximumOffset, minimumOffset))
    }
}
