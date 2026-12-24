/**
 * File: FadeInOnChange.swift
 * --------------------------
 * Layer: UI
 * Description: Fades a view's content in when what it shows is replaced as a whole (another month, another view of a
 *              base), without animating the layout inside it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import SwiftUI

/// Content replaced as a whole fades in where a cut would flash. Only the opacity is animated: rows and cells are laid
/// out once, at their places, however many there are. The same under Reduce Motion, which asks for fades. The content is
/// already faint in the update that brings it, so no frame shows it whole before the fade; not invisible, since the fade
/// begins only once the new rows or cards are laid out, and the page was blank until then.
///
/// Keyframes, not a state set in `onChange`: the opacity then went down and up again within one update, of which SwiftUI
/// draws only the end, and nothing faded (HUNT-1233).
struct FadeInOnChange<Value: Equatable>: ViewModifier {
    let value: Value
    private static var fadeSeconds: Double { 0.2 }
    private static var startingOpacity: Double { 0.35 }

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 1.0, trigger: value) { content, opacity in
            content.opacity(opacity)
        } keyframes: { _ in
            MoveKeyframe(Self.startingOpacity)
            CubicKeyframe(1, duration: Self.fadeSeconds)
        }
    }
}

extension View {
    /// Fades the view in each time `value`, which names what it shows, changes.
    func fadesIn(onChangeOf value: some Equatable) -> some View { modifier(FadeInOnChange(value: value)) }
}
