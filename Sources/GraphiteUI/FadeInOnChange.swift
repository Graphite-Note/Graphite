/**
 * File: FadeInOnChange.swift
 * --------------------------
 * Layer: UI
 * Description: Fades a view's content in when what it shows is replaced as a whole (another month, another view of a
 *              base), without animating the layout inside it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import SwiftUI

/// Content replaced as a whole fades in where a cut would flash. Only the opacity is animated: rows and cells are laid
/// out once, at their places, however many there are. The same under Reduce Motion, which asks for fades.
struct FadeInOnChange<Value: Equatable>: ViewModifier {
    let value: Value
    private static var fadeSeconds: Double { 0.2 }

    func body(content: Content) -> some View {
        let fadeSeconds = Self.fadeSeconds
        return content.keyframeAnimator(initialValue: 1.0, trigger: value) { shownContent, opacity in
            shownContent.opacity(opacity)
        } keyframes: { _ in
            KeyframeTrack {
                MoveKeyframe(0.0)
                CubicKeyframe(1.0, duration: fadeSeconds)
            }
        }
    }
}

extension View {
    /// Fades the view in each time `value`, which names what it shows, changes.
    func fadesIn(onChangeOf value: some Equatable) -> some View { modifier(FadeInOnChange(value: value)) }
}
