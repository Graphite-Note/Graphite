/**
 * File: FloatingUndoRedo.swift
 * ----------------------------
 * Layer: UI
 * Description: The iPhone's small floating Undo and Redo over a note being edited while the keyboard is hidden,
 *              when the keyboard bar that holds them is gone with the keyboard.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI

/// When the floating Undo and Redo show: on a phone's compact width, while the note is edited with
/// the keyboard hidden, and while there is something to undo or redo. With the keyboard up they are
/// in the keyboard bar; in the reading view nothing is edited.
enum FloatingUndoRedoVisibility {
    static func isShown(isPhone: Bool, isCompactWidth: Bool, isEditing: Bool, isKeyboardShown: Bool, canUndo: Bool, canRedo: Bool) -> Bool {
        isPhone && isCompactWidth && isEditing && !isKeyboardShown && (canUndo || canRedo)
    }
}

#if os(iOS)
/// A glass capsule with Undo and Redo at the note's trailing bottom corner, above the bottom bar,
/// as the draft showed. Each keeps its long press, Move Through Changes (`UndoRedoButtons`).
struct FloatingUndoRedo: ViewModifier {
    let availability: UndoAvailability
    let isEditing: Bool
    let isCompactWidth: Bool
    @State private var isKeyboardShown = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottomTrailing) {
                if isShown {
                    HStack(spacing: 0) {
                        UndoRedoButtons(availability: availability)
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .padding(.horizontal, 4)
                    .tint(.primary)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(16)
                    .transition(.scale(scale: 0.8, anchor: .bottomTrailing).combined(with: .opacity))
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Undo and Redo")
                }
            }
            .animation(GraphiteMotion.animation(for: .control), value: isShown)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isKeyboardShown = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isKeyboardShown = false }
    }

    private var isShown: Bool {
        FloatingUndoRedoVisibility.isShown(isPhone: UIDevice.current.userInterfaceIdiom == .phone, isCompactWidth: isCompactWidth, isEditing: isEditing,
                                           isKeyboardShown: isKeyboardShown, canUndo: availability.canUndo, canRedo: availability.canRedo)
    }
}
#endif
