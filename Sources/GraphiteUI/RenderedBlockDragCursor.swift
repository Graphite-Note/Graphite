/**
 * File: RenderedBlockDragCursor.swift
 * -----------------------------------
 * Layer: UI
 * Description: A rendered block following the Mac's pointer: its table tells where the pointer is, and the note's text
 *              view shows a handle's cursor (a table's grip: the open hand) in place of its I-beam.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import CoreGraphics
#if os(macOS)
import AppKit
#endif

extension RenderedBlockMenuContext {
    /// The table's strips and grips follow the pointer over the block, and its grips show the open hand.
    func followPointer(over editor: LivePreviewTableEditor) {
        pointerMoved = { [weak editor] point in editor?.pointerMoved(toPointInBlock: point) }
        dragCursorAtPoint = { [weak editor] point in editor?.dragCursor(atPointInBlock: point) }
    }

    /// The same for each table of a callout.
    func followPointer(over editors: LivePreviewCalloutTableEditors) {
        pointerMoved = { [weak editors] point in editors?.pointerMoved(toPointInBlock: point) }
        dragCursorAtPoint = { [weak editors] point in editors?.dragCursor(atPointInBlock: point) }
    }
}

#if os(macOS)
extension RenderedBlockHostingView {
    /// The cursor of a handle of the block under `locationInWindow`; nil where the block has none or is not there.
    func dragCursor(atWindowPoint locationInWindow: CGPoint) -> DragCursor? {
        guard !isHidden, let dragCursorAtPoint = blockMenu?.context.dragCursorAtPoint else { return nil }
        let point = convert(locationInWindow, from: nil)
        guard bounds.contains(point) else { return nil }
        return dragCursorAtPoint(isFlipped ? point : CGPoint(x: point.x, y: bounds.height - point.y))
    }
}

extension MarkdownMacTextView {
    /// Shows the cursor of a rendered block's handle under the pointer, which the text's I-beam covered: SwiftUI's pointer
    /// style does not reach the block's views from under the text (HUNT-389). False where no handle is under the pointer.
    @discardableResult
    func showBlockDragCursor(at locationInWindow: CGPoint) -> Bool {
        for case let block as RenderedBlockHostingView in subviews {
            guard let cursor = block.dragCursor(atWindowPoint: locationInWindow) else { continue }
            cursor.cursor.set()
            return true
        }
        return false
    }
}
#endif
