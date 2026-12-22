/**
 * File: DelayedAppearance.swift
 * -----------------------------
 * Layer: UI
 * Description: Shows a view that stands in for content still loading only once the wait is long enough to notice, and
 *              fades it in, so content that arrives in a moment is not preceded by a flash of a spinner.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import SwiftUI

/// Keeps a stand-in (a spinner, a picture's empty frame) invisible for a short moment, then fades it in. It takes its
/// room from the start, so nothing moves when it shows.
struct DelayedAppearance: ViewModifier {
    /// The wait a person does not notice as one.
    static let delaySeconds = 0.3
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .onAppear {
                // A fade also under Reduce Motion, which asks for fades in place of movement.
                withAnimation(GraphiteMotion.spring(for: .control).delay(Self.delaySeconds)) { isVisible = true }
            }
    }
}

extension View {
    /// Stays invisible for a moment, then fades in: for what stands in for content still loading.
    func appearsAfterDelay() -> some View { modifier(DelayedAppearance()) }
}
