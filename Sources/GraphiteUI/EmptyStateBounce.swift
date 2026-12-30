/**
 * File: EmptyStateBounce.swift
 * ----------------------------
 * Layer: UI
 * Description: An empty screen on the iPad and the iPhone gives under a pull and springs back, as a list with rows does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

/// Centres what an empty screen says in a scroll view that bounces though there is nothing to scroll. On the Mac, where
/// nothing is pulled, the content is left as it is.
struct EmptyStateBounce: ViewModifier {
    /// Off for a view that is part of another's scroll, such as a base embedded in a note.
    var isEnabled = true

    func body(content: Content) -> some View {
        #if os(macOS)
        content
        #else
        if isEnabled {
            ScrollView {
                content.containerRelativeFrame([.horizontal, .vertical])
            }
            .scrollBounceBehavior(.always)
        } else {
            content
        }
        #endif
    }
}
