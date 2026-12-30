/**
 * File: SuggestionRowButtonStyle.swift
 * ------------------------------------
 * Layer: UI
 * Description: A row of a list of suggestions or of the quick switcher: the fill of the selected row, of the one pressed and,
 *              on the Mac, of the one under the pointer.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import SwiftUI

/// A whole row as a button. The selected row keeps the accent; another one answers at touch-down and, with a pointer, as
/// the pointer comes over it.
struct SuggestionRowButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        SuggestionRowFill(isSelected: isSelected, isPressed: configuration.isPressed) { configuration.label }
    }
}

private struct SuggestionRowFill<Label: View>: View {
    let isSelected: Bool
    let isPressed: Bool
    @ViewBuilder let label: Label
    @Environment(\.accent) private var accent
    @State private var isPointerOver = false

    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: GraphiteChrome.menuCornerRadius - 4) }
    private static var selectedOpacity: Double { 0.18 }
    private static var pressedSelectedOpacity: Double { 0.3 }

    private var fill: Color {
        if isSelected { return accent.opacity(isPressed ? Self.pressedSelectedOpacity : Self.selectedOpacity) }
        if isPressed { return GraphiteChrome.selectedFill }
        return isPointerOver ? GraphiteChrome.hoverFill : .clear
    }

    var body: some View {
        label
            .background(fill, in: Self.shape)
            .contentShape(Rectangle())
            .onHover { isOver in isPointerOver = isOver }
    }
}
