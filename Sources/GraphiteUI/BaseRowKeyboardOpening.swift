/**
 * File: BaseRowKeyboardOpening.swift
 * ----------------------------------
 * Layer: UI
 * Description: Opens the note of a base's row, card or calendar entry from the keyboard, as a click on it does.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

/// Lets Tab reach a view that opens on a click, and Space or Return open it. As for a button, that is so only while the
/// system's keyboard navigation is on. A row's own tap gesture gives the keyboard nothing to press.
private struct OpeningFromKeyboard: ViewModifier {
    let isOffered: Bool
    let open: () -> Void
    @Environment(\.readingIsPrinted) private var isPrinted
    @Environment(\.rowOpeningFocusInteractions) private var focusInteractions

    func body(content: Content) -> some View {
        if isOffered, !isPrinted {
            content
                .focusable(true, interactions: focusInteractions)
                .onKeyPress(keys: [.space, .return], phases: .down) { keyPress in
                    guard keyPress.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
                    open()
                    return .handled
                }
        } else {
            content
        }
    }
}

extension EnvironmentValues {
    /// As a button's: only the system's keyboard navigation reaches it. A test cannot turn that on, so it asks for the
    /// interactions a text field has.
    @Entry var rowOpeningFocusInteractions: FocusInteractions = .activate
}

extension View {
    func opensFromKeyboard(isOffered: Bool = true, _ open: @escaping () -> Void) -> some View {
        modifier(OpeningFromKeyboard(isOffered: isOffered, open: open))
    }

    /// The same for a row that shows a property's value where its note's name would be. The stop lies behind the value, not
    /// around it: around it, it would take Space and Return from a link or a text field in the value.
    func opensFromKeyboardBehindValue(of path: VaultPath, isOffered: Bool = true, _ open: @escaping () -> Void) -> some View {
        background {
            if isOffered {
                Color.clear
                    .frame(minWidth: 12, minHeight: 12)
                    .opensFromKeyboard(open)
                    .accessibilityElement()
                    .accessibilityLabel("Open \(path.stem)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { open() }
            }
        }
    }
}
