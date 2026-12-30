/**
 * File: PencilSelectionPill.swift
 * -------------------------------
 * Layer: UI
 * Description: The faint fill behind the tool or the size in use on the Pencil bar: one per group, which slides to
 *              the one chosen instead of vanishing in one place and appearing in another.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import SwiftUI

/// The fill behind the chosen one of a row of buttons of equal width, moved by an offset. Not a matched geometry effect,
/// which crashed in a bar (`NoteViewModeControl`). Drawn in the row's background, so it takes no part in the layout.
struct PencilSelectionPill: ViewModifier {
    /// Which of the row's buttons is chosen; nil when none of them is, as for a tool folded into More.
    let chosenIndex: Int?
    /// The square that is filled, centered in the button.
    let side: CGFloat
    /// The distance from one button's middle to the next.
    let pitch: CGFloat

    /// How far from the row's leading end the pill stands.
    static func offset(chosenIndex: Int, pitch: CGFloat) -> CGFloat { CGFloat(chosenIndex) * pitch }

    func body(content: Content) -> some View {
        content.background(alignment: .leading) {
            ZStack {
                if let chosenIndex {
                    RoundedRectangle(cornerRadius: GraphiteChrome.cornerRadius, style: .continuous)
                        .fill(PencilToolbarMetrics.selectedFill)
                        .frame(width: side, height: side)
                        .frame(width: pitch)
                        .offset(x: Self.offset(chosenIndex: chosenIndex, pitch: pitch))
                        .transition(.opacity)
                }
            }
            .animation(GraphiteMotion.animation(for: .control), value: chosenIndex)
        }
    }
}
#endif
