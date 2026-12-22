/**
 * File: RenderedBlockPointerFollower.swift
 * ----------------------------------------
 * Layer: UI
 * Description: On the iPad and the iPhone, tells a rendered block's view that follows the pointer (a table's strips, grips
 *              and picture buttons) where the pointer or a held Apple Pencil is, as the Mac's block view does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if canImport(UIKit)
import UIKit

/// The pointer, or an Apple Pencil held over the screen, over a rendered block. The block's UIKit view follows it and not the
/// table's own SwiftUI layer: a layer with `onContinuousHover` takes every touch a finger's width covers, also where its
/// content shape leaves a hole for a player's controls, so a tap on a recording's play button opened its cell (HUNT-445).
final class RenderedBlockPointerFollower: UIHoverGestureRecognizer, UIGestureRecognizerDelegate {
    let context: RenderedBlockMenuContext

    init(context: RenderedBlockMenuContext) {
        self.context = context
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(pointerDidMove))
        delegate = self
    }

    @objc private func pointerDidMove() {
        context.pointerMoved?(state == .began || state == .changed ? location(in: view) : nil)
    }

    /// The links and the text inside the block keep their own following of the pointer.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
}
#endif
