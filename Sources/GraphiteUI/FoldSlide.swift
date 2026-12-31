/**
 * File: FoldSlide.swift
 * ---------------------
 * Layer: UI
 * Description: A fold in the iPad's and iPhone's note editor slides: what is under the folded line moves up to it, or down
 *              from it, instead of the page changing between two frames. TextKit lays the new page out at once, so the
 *              motion is made of pictures of the page before and after, laid over the note while it lasts.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import CoreGraphics

/// Which part of which picture of the page moves where while a fold slides. Heights are in points from the top of the
/// visible note, down.
struct FoldSlidePlan: Equatable {
    enum Picture: Equatable { case beforeTheFold, afterTheFold }

    /// The part of a picture between `top` and `bottom`, moved from `startOffset` to `endOffset` below where the picture
    /// has it, and faded from `startOpacity` to `endOpacity`.
    struct Slice: Equatable {
        let picture: Picture
        let top: CGFloat
        let bottom: CGFloat
        let startOffset: CGFloat
        let endOffset: CGFloat
        var startOpacity: CGFloat = 1
        var endOpacity: CGFloat = 1
    }

    /// Above this nothing changes, and the note itself shows.
    let top: CGFloat
    /// From back to front.
    let slices: [Slice]

    /// - Parameters:
    ///   - headerBottom: Where the folded line ends, before and after.
    ///   - followingTop: Where the first line after the section starts, before and after; the bottom of the view or past
    ///     it when it is not in sight.
    init(isFolding: Bool, height: CGFloat, headerBottomBefore: CGFloat, headerBottomAfter: CGFloat,
         followingTopBefore: CGFloat, followingTopAfter: CGFloat) {
        let headerBefore = min(max(headerBottomBefore, 0), height)
        let headerAfter = min(max(headerBottomAfter, 0), height)
        let followingBefore = min(max(followingTopBefore, headerBefore), height)
        let followingAfter = min(max(followingTopAfter, headerAfter), height)
        var slices: [Slice] = []
        // What is hidden or shown, under what moves over it.
        if isFolding, followingBefore > headerBefore {
            slices.append(Slice(picture: .beforeTheFold, top: headerBefore, bottom: followingBefore,
                                startOffset: 0, endOffset: headerAfter - headerBefore, endOpacity: 0))
        } else if !isFolding, followingAfter > headerAfter {
            slices.append(Slice(picture: .afterTheFold, top: headerAfter, bottom: followingAfter,
                                startOffset: headerBefore - headerAfter, endOffset: 0, startOpacity: 0))
        }
        // What follows the section: the taller page's picture of it, so no empty room shows as it moves.
        if isFolding, height > followingAfter {
            slices.append(Slice(picture: .afterTheFold, top: followingAfter, bottom: height,
                                startOffset: followingBefore - followingAfter, endOffset: 0))
        } else if !isFolding, height > followingBefore {
            slices.append(Slice(picture: .beforeTheFold, top: followingBefore, bottom: height,
                                startOffset: 0, endOffset: followingAfter - followingBefore))
        }
        // The page had to scroll, as at the end of a note: the folded line and what is above it move too.
        let headerMoved = abs(headerBefore - headerAfter) > 0.5
        if headerMoved {
            slices.append(Slice(picture: .afterTheFold, top: 0, bottom: headerAfter, startOffset: headerBefore - headerAfter, endOffset: 0))
        }
        top = headerMoved ? 0 : headerAfter
        self.slices = slices
    }
}

#if canImport(UIKit)
import UIKit

/// Plays one editor's fold slides.
@MainActor
final class FoldSlide {
    private var cover: UIView?

    /// Makes `change`, which folds or unfolds the section whose line starts at `headerLocation` and after which the line at
    /// `followingLocation` comes, and slides the page to its new shape. The folded line stays where it is on screen. Only
    /// `change` under Reduce Motion, while the line is not in sight, or where the page has to scroll.
    func run(headerLocation: Int, followingLocation: Int, isFolding: Bool, in textView: UITextView, pageColor: UIColor,
             change: () -> Void) {
        end()
        let height = textView.bounds.height
        guard textView.window != nil, let headerBefore = Self.lineFrame(at: headerLocation, in: textView)?.maxY,
              headerBefore > 0, headerBefore < height else { return change() }
        guard !GraphiteMotion.isReduced, let container = textView.superview,
              let pictureBefore = textView.snapshotView(afterScreenUpdates: false) else {
            change()
            return Self.layOut(textView, keepingLineAt: headerLocation, endingAt: headerBefore)
        }
        let followingBefore = Self.lineFrame(at: followingLocation, in: textView)?.minY ?? height
        // The page as it was stays over the note while the note takes its new shape under it.
        let cover = Self.cover(of: textView, showing: pictureBefore, pageColor: pageColor)
        container.insertSubview(cover, aboveSubview: textView)
        change()
        Self.layOut(textView, keepingLineAt: headerLocation, endingAt: headerBefore)
        // Where the page had to scroll, as at the end of a note, it changes at once: on an iPhone a picture of the page after
        // a scroll is black under the status bar.
        guard let headerAfter = Self.lineFrame(at: headerLocation, in: textView)?.maxY, abs(headerAfter - headerBefore) <= 0.5 else {
            return cover.removeFromSuperview()
        }
        let followingAfter = Self.lineFrame(at: followingLocation, in: textView)?.minY ?? height
        let plan = FoldSlidePlan(isFolding: isFolding, height: height, headerBottomBefore: headerBefore, headerBottomAfter: headerAfter,
                                 followingTopBefore: followingBefore, followingTopAfter: followingAfter)
        // Every picture is taken while the old page still covers the note: taking one after a layout shows the screen as it
        // is at that moment, which with the old page already gone was an empty one for a frame.
        let pictures = plan.slices.map { slice in
            slice.picture == .beforeTheFold ? pictureBefore : textView.snapshotView(afterScreenUpdates: true)
        }
        pictureBefore.removeFromSuperview()
        let moves = Self.add(plan, to: cover, pictures: pictures, of: textView, pageColor: pageColor)
        guard !moves.isEmpty else { return cover.removeFromSuperview() }
        self.cover = cover
        GraphiteMotion.animate(GraphiteMotion.animation(for: .control), changes: {
            for move in moves { move() }
        }, completion: { [weak self, weak cover] in
            cover?.removeFromSuperview()
            if self?.cover === cover { self?.cover = nil }
        })
    }

    /// Shows the note itself at once, as a scroll by hand or the next fold does.
    func end() {
        cover?.removeFromSuperview()
        cover = nil
    }

    /// What lies over the note while a fold slides, showing `picture` to start with.
    private static func cover(of textView: UITextView, showing picture: UIView, pageColor: UIColor) -> UIView {
        let cover = UIView(frame: textView.frame)
        cover.clipsToBounds = true
        cover.isUserInteractionEnabled = false
        cover.accessibilityElementsHidden = true
        // The page's colour hides the note under the cover; the text view itself is clear.
        cover.backgroundColor = pageColor
        cover.addSubview(picture)
        return cover
    }

    /// Puts the plan's slices on the cover, each where it starts, and returns what takes each to where it ends.
    private static func add(_ plan: FoldSlidePlan, to cover: UIView, pictures: [UIView?], of textView: UITextView,
                            pageColor: UIColor) -> [() -> Void] {
        let width = textView.bounds.width
        cover.frame = CGRect(x: textView.frame.minX, y: textView.frame.minY + plan.top, width: width, height: textView.bounds.height - plan.top)
        return zip(plan.slices, pictures).compactMap { slice, picture -> (() -> Void)? in
            guard let picture else { return nil }
            let clip = UIView(frame: CGRect(x: 0, y: slice.top + slice.startOffset - plan.top, width: width, height: slice.bottom - slice.top))
            clip.clipsToBounds = true
            clip.backgroundColor = pageColor
            clip.alpha = slice.startOpacity
            picture.frame.origin = CGPoint(x: 0, y: -slice.top)
            clip.addSubview(picture)
            cover.addSubview(clip)
            return {
                clip.frame.origin.y = slice.top + slice.endOffset - plan.top
                clip.alpha = slice.endOpacity
            }
        }
    }

    /// Lays the lines and the rendered blocks on screen out now, not at the next frame, so the page can be pictured.
    private static func layOut(_ textView: UITextView) {
        textView.layoutIfNeeded()
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        textView.setNeedsLayout()
        textView.layoutIfNeeded()
    }

    /// Lays the page out and puts the line at `location` back where it ended on screen. The layout can keep the lines
    /// below in place instead, as when a section just jumped to is unfolded, and the line that was tapped would leave the
    /// screen. At the end of a note the page cannot keep it there and the line moves as far as it has to.
    private static func layOut(_ textView: UITextView, keepingLineAt location: Int, endingAt end: CGFloat) {
        layOut(textView)
        if let ending = lineFrame(at: location, in: textView)?.maxY, abs(ending - end) <= 0.5 { return }
        guard let textLayoutManager = textView.textLayoutManager, let contentManager = textLayoutManager.textContentManager,
              let textLocation = contentManager.location(contentManager.documentRange.location, offsetBy: location),
              let throughLine = NSTextRange(location: contentManager.documentRange.location, end: textLocation) else { return }
        textLayoutManager.ensureLayout(for: throughLine)
        guard let fragment = textLayoutManager.textLayoutFragment(for: textLocation) else { return }
        let insets = textView.textContainerInset
        let contentHeight = max(textView.contentSize.height,
                                textLayoutManager.usageBoundsForTextContainer.maxY + insets.top + insets.bottom)
        let lowest = -textView.adjustedContentInset.top
        let highest = max(lowest, contentHeight - textView.bounds.height + textView.adjustedContentInset.bottom)
        let offset = min(max(lowest, fragment.layoutFragmentFrame.maxY + insets.top - end), highest)
        textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: offset), animated: false)
        layOut(textView)
    }

    /// The frame of the laid-out paragraph starting at `location`, from the top of the visible note.
    private static func lineFrame(at location: Int, in textView: UITextView) -> CGRect? {
        guard location < textView.textStorage.length, let textLayoutManager = textView.textLayoutManager,
              let contentManager = textLayoutManager.textContentManager,
              let textLocation = contentManager.location(contentManager.documentRange.location, offsetBy: location),
              let fragment = textLayoutManager.textLayoutFragment(for: textLocation), fragment.state == .layoutAvailable else { return nil }
        return fragment.layoutFragmentFrame.offsetBy(dx: 0, dy: textView.textContainerInset.top - textView.contentOffset.y)
    }
}
#endif
