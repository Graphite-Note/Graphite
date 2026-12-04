/**
 * File: PointerHoverHighlight.swift
 * ---------------------------------
 * Layer: UI
 * Description: The iPad pointer's highlight on Graphite's own bar buttons and tabs, which the system gives its own
 *              buttons but not ones Graphite draws; the Mac's pointer has no such effect.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import SwiftUI

extension View {
    /// The pointer's highlight under a trackpad or mouse on an iPad: the pointer takes the shape of the control and lights
    /// it, as it does the system's toolbar buttons. Buttons Graphite draws itself (a plain or custom button style) have
    /// none otherwise. Nothing changes on the Mac or by touch.
    func pointerHoverHighlight() -> some View {
        #if os(iOS)
        hoverEffect(.highlight)
        #else
        self
        #endif
    }

    /// The highlight in `shape`, for a control whose drawn shape differs from its frame (a rounded tab).
    func pointerHoverHighlight(in shape: some Shape) -> some View {
        #if os(iOS)
        contentShape(.hoverEffect, shape).hoverEffect(.highlight)
        #else
        self
        #endif
    }
}
