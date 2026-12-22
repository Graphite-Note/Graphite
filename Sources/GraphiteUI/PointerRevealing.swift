/**
 * File: PointerRevealing.swift
 * ----------------------------
 * Layer: UI
 * Description: A view whose small controls (a tag's ×, a heading's fold chevron) show on the Mac only while the pointer is
 *              over it, as in Obsidian, and always on a touch screen, which has no pointer to show them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import SwiftUI

/// Content told whether to show its controls: on the Mac while the pointer is over it, or always with VoiceOver on, which
/// passes over a control that is not shown; on a touch screen always.
struct PointerRevealing<Content: View>: View {
    /// How far before the content its controls are drawn (a heading's chevron sits in the margin), so the pointer on
    /// a control still counts as over the content.
    var leadingReach: CGFloat = 0
    @ViewBuilder let content: (_ showsControls: Bool) -> Content
    @State private var isPointerInside = false
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

    var body: some View {
        #if os(macOS)
        content(isPointerInside || isVoiceOverEnabled)
            .padding(.leading, leadingReach)
            .contentShape(Rectangle())
            .onHover { isInside in isPointerInside = isInside }
            .padding(.leading, -leadingReach)
        #else
        content(true)
        #endif
    }
}
