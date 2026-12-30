/**
 * File: KeyboardOverlapFallback.swift
 * -----------------------------------
 * Layer: UI
 * Description: Follows the keyboard's upper edge in the window, and keeps what lies along the bottom clear of it before
 *              iOS 27, where the room SwiftUI leaves is too small by the height of the bar the keyboard before had.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import SwiftUI

extension View {
    /// Lifts the view over the keyboard by what SwiftUI left out. On iOS 26 the first keyboard after a note's, which has
    /// Graphite's bar, covered the find panel's field: SwiftUI takes the bar's height off the new keyboard's, which has
    /// none (52 points on an iPhone and an iPad with 26.5 on 2026-12-28; iOS 27 leaves the right room).
    @ViewBuilder func clearOfKeyboard() -> some View {
        #if os(iOS)
        if #available(iOS 27, *) {
            self
        } else {
            modifier(ClearOfKeyboard())
        }
        #else
        self
        #endif
    }
}

/// How much of a view the keyboard covers. Pure values.
enum KeyboardOverlap {
    /// - Parameters:
    ///   - viewBottom: The view's lower edge in its window.
    ///   - keyboardTop: The keyboard's upper edge there, nil while none stands along the screen's bottom.
    static func height(viewBottom: CGFloat, keyboardTop: CGFloat?) -> CGFloat {
        guard let keyboardTop else { return 0 }
        return max(viewBottom - keyboardTop, 0)
    }

    /// Whether a keyboard of this frame on the screen stands along the bottom: an iPad's small keyboard floats over the
    /// window, which gives it no room, and one that is put away lies below the screen, or beside it when it slid away with
    /// its page.
    static func isAlongTheBottom(keyboardFrame: CGRect, screenBounds: CGRect) -> Bool {
        keyboardFrame.height > 0 && keyboardFrame.intersects(screenBounds) && keyboardFrame.maxY >= screenBounds.maxY - 1
    }
}

#if os(iOS)
/// The keyboard reports its place on the screen, which an iPad's window need not fill.
private struct ClearOfKeyboard: ViewModifier {
    @State private var keyboardTop: CGFloat?
    /// The lower edge of the room SwiftUI leaves, which the padding does not move.
    @State private var roomBottom: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.bottom, KeyboardOverlap.height(viewBottom: roomBottom, keyboardTop: keyboardTop))
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.frame(in: .global).maxY } action: { bottom in roomBottom = bottom }
            .followingKeyboardTop($keyboardTop)
    }
}

extension View {
    /// Keeps the upper edge in the window of the keyboard along the screen's bottom, its bar included; nil while there is
    /// none. Told as the keyboard starts to move, so the edge is where it will stand.
    func followingKeyboardTop(_ keyboardTop: Binding<CGFloat?>) -> some View {
        modifier(FollowingKeyboardTop(keyboardTop: keyboardTop))
    }
}

private struct FollowingKeyboardTop: ViewModifier {
    @Binding var keyboardTop: CGFloat?
    @State private var window = WindowSceneHolder()

    func body(content: Content) -> some View {
        content
            .background { WindowSceneReader(holder: window) }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { notification in
                keyboardTop = keyboardTopInTheWindow(notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect)
            }
    }

    private func keyboardTopInTheWindow(_ frame: CGRect?) -> CGFloat? {
        guard let frame, let scene = window.windowScene,
              KeyboardOverlap.isAlongTheBottom(keyboardFrame: frame, screenBounds: scene.screen.bounds) else { return nil }
        return scene.effectiveGeometry.coordinateSpace.convert(frame, from: scene.screen.coordinateSpace).minY
    }
}
#endif
