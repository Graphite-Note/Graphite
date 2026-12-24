/**
 * File: PageHeaderViewHeight.swift
 * --------------------------------
 * Layer: UI
 * Description: The height of the note's view that its cover is sized from: the whole height, also while the keyboard has
 *              taken the lower part of it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import CoreGraphics

/// A cover takes a share of the view's height. Sized from the height the keyboard leaves, it shrank as a tap in the note
/// brought the keyboard, and the whole page jumped up under the finger. While a keyboard is up the tallest height seen is
/// kept, until the view has another width or its window another size; without one the cover follows the view, as when a
/// split leaves it the upper half of an upright iPad.
struct PageHeaderViewHeight: Equatable {
    /// From before the keyboard takes its part of the view until the view has it back.
    var isKeyboardUp = false
    private(set) var height: CGFloat = 0
    private var width: CGFloat = 0
    private var windowSize = CGSize.zero

    mutating func follow(viewSize: CGSize, windowSize newWindowSize: CGSize) {
        let keepsTallest = isKeyboardUp && viewSize.width == width && newWindowSize == windowSize
        width = viewSize.width
        windowSize = newWindowSize
        height = keepsTallest ? max(height, viewSize.height) : viewSize.height
    }
}
