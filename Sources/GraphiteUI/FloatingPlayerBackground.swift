/**
 * File: FloatingPlayerBackground.swift
 * ------------------------------------
 * Layer: UI
 * Description: The dark panel a floating player lies on, and its menus drawn as their labels alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import SwiftUI

/// The player's dark panel: a thick material dimmed with black, opaque with Reduce
/// Transparency, and more opaque with a light edge with Increase Contrast.
struct FloatingPlayerBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    static let cornerRadius: CGFloat = 22
    /// The black over the material: enough that white labels keep 4.5:1 over a white page.
    static let dimming = 0.42
    static let increasedContrastDimming = 0.62
    /// The panel's color with Reduce Transparency, the system's dark grouped background.
    static let opaqueColor = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)

    var body: some View {
        let isIncreased = contrast == .increased
        fill(in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous), isIncreased: isIncreased)
            .compositingGroup()
            .shadow(color: .black.opacity(0.28), radius: 14, y: 4)
    }

    @ViewBuilder private func fill<S: InsettableShape>(in shape: S, isIncreased: Bool) -> some View {
        if reduceTransparency {
            shape.fill(Self.opaqueColor)
                .overlay { shape.strokeBorder(Color.white.opacity(isIncreased ? 0.7 : 0.14), lineWidth: isIncreased ? 1 : 0.5) }
        } else {
            shape.fill(.thickMaterial)
                .overlay { shape.fill(Color.black.opacity(isIncreased ? Self.increasedContrastDimming : Self.dimming)) }
                .overlay { shape.strokeBorder(Color.white.opacity(isIncreased ? 0.7 : 0.14), lineWidth: isIncreased ? 1 : 0.5) }
        }
    }
}

extension View {
    /// A menu of the player drawn as its label alone, as the player's buttons are: the Mac draws a menu as a bordered
    /// pull-down button with an arrow, which stood out of the panel at both ends of its row.
    func floatingPlayerMenuStyle() -> some View {
        #if os(macOS)
        menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        #else
        self
        #endif
    }
}
