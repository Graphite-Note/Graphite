/**
 * File: BaseRowKeyboardOpening.swift
 * ----------------------------------
 * Layer: UI
 * Description: Opens the note of a base's row, card or calendar entry from the keyboard, as a click on it does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// Lets Tab reach a view that opens on a click, and Space or Return open it. As for a button, that is so only while the
/// system's keyboard navigation is on. A row's own tap gesture gives the keyboard nothing to press.
private struct OpeningFromKeyboard: ViewModifier {
    let isOffered: Bool
    let open: () -> Void
    @Environment(\.readingIsPrinted) private var isPrinted

    func body(content: Content) -> some View {
        if isOffered, !isPrinted {
            content
                .focusable(true, interactions: .activate)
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
