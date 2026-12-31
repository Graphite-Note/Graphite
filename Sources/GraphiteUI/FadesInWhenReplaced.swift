/**
 * File: FadesInWhenReplaced.swift
 * -------------------------------
 * Layer: UI
 * Description: Content that takes the place of another, such as another vault's documents, fades in rather than cutting.
 *              Only the new content is drawn: nothing of the old one is kept alive for a cross-fade.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import SwiftUI

struct FadesInWhenReplaced<Identity: Equatable>: ViewModifier {
    let identity: Identity
    @State private var opacity: Double = 1

    func body(content: Content) -> some View {
        content
            .opacity(opacity)
            .onChange(of: identity) {
                opacity = 0
                // A fade is no movement, so it stays under Reduce Motion.
                withAnimation(GraphiteMotion.spring(for: .surface)) { opacity = 1 }
            }
    }
}
