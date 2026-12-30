/**
 * File: TickingCheckbox.swift
 * ---------------------------
 * Layer: UI
 * Description: The checkbox of a base's cell and of a checkbox property, which ticks as a note's task does: the symbol
 *              turns into its other form, the box grows a little and springs back, and the finger feels it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

/// The square that turns into a ticked one. `tapCount` counts the taps on it, each of which makes it grow and settle.
struct TickingCheckboxSymbol: View {
    let isChecked: Bool
    var tapCount = 0

    var body: some View {
        Image(systemName: isChecked ? "checkmark.square.fill" : "square")
            .foregroundStyle(isChecked ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary))
            .contentTransition(.symbolEffect(.replace))
            .animation(GraphiteMotion.animation(for: .control), value: isChecked)
            .phaseAnimator([1.0, 1.25, 1.0], trigger: tapCount) { view, scale in view.scaleEffect(scale) } animation: { _ in
                GraphiteMotion.animation(for: .control)
            }
    }
}

/// A checkbox that can be tapped. Its button style, font and accessibility are the caller's.
struct TickingCheckboxButton: View {
    let isChecked: Bool
    /// False where the save that follows is felt instead.
    var playsHaptic = true
    let toggle: () -> Void
    @State private var tapCount = 0

    var body: some View {
        Button {
            tapCount += 1
            toggle()
        } label: {
            TickingCheckboxSymbol(isChecked: isChecked, tapCount: tapCount)
        }
        .sensoryFeedback(trigger: tapCount) { _, _ in playsHaptic ? HapticMoment.commit.sensoryFeedback : nil }
    }
}
