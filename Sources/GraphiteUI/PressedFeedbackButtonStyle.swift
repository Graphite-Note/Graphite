/**
 * File: PressedFeedbackButtonStyle.swift
 * --------------------------------------
 * Layer: UI
 * Description: The pressed state of the buttons Graphite draws itself (chips, tiles, cards, days): they dim and shrink a
 *              little under the finger at once, as the system's own controls answer a touch before their action runs.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import SwiftUI

/// A button drawn by its label alone, as the plain style draws it, that answers a press.
struct PressedFeedbackButtonStyle: ButtonStyle {
    static let pressedOpacity = 0.6
    /// How far a chip or a tile shrinks; a row as wide as its list only dims, as the system's rows do.
    static let pressedScale: CGFloat = 0.97
    /// As faint as the system draws a disabled button's label.
    static let disabledOpacity = 0.4
    var shrinks = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(!isEnabled ? Self.disabledOpacity : configuration.isPressed ? Self.pressedOpacity : 1)
            .scaleEffect(configuration.isPressed && shrinks && !GraphiteMotion.isReduced ? Self.pressedScale : 1)
            // At once at touch-down; only the release eases back, so a quick tap is seen too.
            .animation(configuration.isPressed ? nil : GraphiteMotion.spring(for: .control), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressedFeedbackButtonStyle {
    /// A chip, tile or card drawn by its label, which dims and shrinks while pressed.
    static var pressedFeedback: PressedFeedbackButtonStyle { PressedFeedbackButtonStyle() }
    /// A row drawn by its label, which dims while pressed.
    static var pressedRowFeedback: PressedFeedbackButtonStyle { PressedFeedbackButtonStyle(shrinks: false) }
}
