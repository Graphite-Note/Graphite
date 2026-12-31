/**
 * File: ReadingPlaceLeft.swift
 * ----------------------------
 * Layer: UI
 * Description: The text at the top of the reading view when its tab was left, or when the note changed above it, and the way
 *              back to it.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 30/12/2026
 */

import CoreGraphics
import SwiftUI

/// The block at the top of the reading view, and how it stood there. How far the view was scrolled does not say it: the lazy
/// stack goes by its estimate of the blocks it has not made, another one each time the view is made, and the same distance
/// down a long note showed text up to a screen away (HUNT-1197).
struct ReadingPlaceLeft: Equatable {
    let blockIdentifier: String
    /// From the visible top to the block's: below zero for a block scrolled partly out of sight.
    let distanceBelowTop: CGFloat
    let blockHeight: CGFloat

    /// How far down the view has to scroll for the block, now at `frame`, to stand as it did. In a view of another width the
    /// block has another height, and as large a part of it stays out of sight.
    func scrollDistance(toBlockAt frame: CGRect, visibleTop: CGFloat) -> CGFloat {
        let scale = distanceBelowTop < 0 && blockHeight > 0 ? frame.height / blockHeight : 1
        return frame.minY - visibleTop - distanceBelowTop * scale
    }

    /// The anchor that shows the block as it stood, for a block the stack has not made; its top for one as tall as the view.
    func anchor(inViewWithHeight viewHeight: CGFloat) -> UnitPoint {
        guard viewHeight > 0, abs(viewHeight - blockHeight) > 1 else { return .top }
        return UnitPoint(x: 0, y: distanceBelowTop / (viewHeight - blockHeight))
    }
}

extension ReadingPlaceLeft {
    /// The same block's place after the note changed above it. The blocks are numbered from the note's start, so a line added
    /// there gives the text in sight another block (HUNT-1842). Nil for a change in the block or below it, which leaves the
    /// view where it is, and where the block is not found again.
    func place(afterChangeFrom oldText: String, _ oldLocations: [ReadingBlockLocation], to newText: String,
               _ newLocations: [ReadingBlockLocation]) -> ReadingPlaceLeft? {
        let oldSource = oldText as NSString, newSource = newText as NSString
        guard let oldIndex = oldLocations.firstIndex(where: { location in location.blockIdentifier == blockIdentifier }),
              let change = TextDifference.changedRanges(from: oldSource, to: newSource),
              NSMaxRange(change.replacedRange) <= oldLocations[oldIndex].noteOffset else { return nil }
        // Nothing changed from the block on, so as many blocks come after it as before.
        let newIndex = newLocations.count - (oldLocations.count - oldIndex)
        guard newLocations.indices.contains(newIndex),
              newLocations[newIndex].noteOffset == oldLocations[oldIndex].noteOffset + newSource.length - oldSource.length else { return nil }
        return ReadingPlaceLeft(blockIdentifier: newLocations[newIndex].blockIdentifier, distanceBelowTop: distanceBelowTop, blockHeight: blockHeight)
    }
}

/// Goes back to the place left while the view is first laid out, so that no frame shows the note anywhere else. Asked for a
/// step after each layout, as the stack corrects its estimate with every block it makes.
struct ReadingReturn: Equatable {
    enum Step: Equatable {
        /// The block is not made yet: the stack is asked for it.
        case showBlock(UnitPoint)
        case scroll(to: CGFloat)
        case arrived
    }

    /// The most steps made: three or four lead there, and a note that keeps changing its height must not be followed for ever.
    static let mostSteps = 12

    let place: ReadingPlaceLeft
    private var stepCount = 0

    init(place: ReadingPlaceLeft) { self.place = place }

    mutating func nextStep(blockFrame: CGRect?, visibleTop: CGFloat, verticalOffset: CGFloat, maximumVerticalOffset: CGFloat, viewHeight: CGFloat) -> Step {
        guard stepCount < Self.mostSteps else { return .arrived }
        stepCount += 1
        guard let blockFrame else { return .showBlock(place.anchor(inViewWithHeight: viewHeight)) }
        let distance = place.scrollDistance(toBlockAt: blockFrame, visibleTop: visibleTop)
        guard abs(distance) >= 0.5 else { return .arrived }
        // The end of the note is as far as it goes, as when it got shorter meanwhile.
        if distance > 0, verticalOffset >= maximumVerticalOffset - 1 { return .arrived }
        return .scroll(to: max(0, verticalOffset + distance))
    }
}
