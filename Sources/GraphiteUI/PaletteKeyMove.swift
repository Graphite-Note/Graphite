/**
 * File: PaletteKeyMove.swift
 * --------------------------
 * Layer: UI
 * Description: The keys that move a palette's selection through its rows.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import SwiftUI

/// A key's move through a palette's rows, as they are drawn: the arrows and the Mac's ⌃N and ⌃P go a row at a time and stop
/// at the ends, as in Spotlight, so a held key never jumps from the last row to the first; Page Up and Page Down go a list's
/// height at a time, and Home and End go to the ends.
enum PaletteKeyMove: Equatable {
    case up, down, pageUp, pageDown, top, bottom

    /// The rows Page Up and Page Down pass: about what the list shows at once, less one, so a row stays in view.
    static let rowsPerPage = 9

    init?(key: KeyEquivalent, modifiers: EventModifiers) {
        // An arrow also reports the numeric pad and function modifiers.
        let chosenModifiers = modifiers.intersection([.command, .control, .option, .shift])
        switch key {
        case .upArrow where chosenModifiers.isEmpty: self = .up
        case .downArrow where chosenModifiers.isEmpty: self = .down
        case .pageUp where chosenModifiers.isEmpty: self = .pageUp
        case .pageDown where chosenModifiers.isEmpty: self = .pageDown
        case .home where chosenModifiers.isEmpty: self = .top
        case .end where chosenModifiers.isEmpty: self = .bottom
        case "p" where chosenModifiers == .control: self = .up
        case "n" where chosenModifiers == .control: self = .down
        default: return nil
        }
    }

    /// The row selected after the move.
    /// - Parameter isDrawnReversed: Whether the first row is drawn at the bottom, as on a phone.
    func selection(from index: Int, rowCount: Int, isDrawnReversed: Bool) -> Int {
        guard rowCount > 0 else { return index }
        let lastIndex = rowCount - 1
        let target = switch self {
        case .up: isDrawnReversed ? index + 1 : index - 1
        case .down: isDrawnReversed ? index - 1 : index + 1
        case .pageUp: isDrawnReversed ? index + Self.rowsPerPage : index - Self.rowsPerPage
        case .pageDown: isDrawnReversed ? index - Self.rowsPerPage : index + Self.rowsPerPage
        case .top: isDrawnReversed ? lastIndex : 0
        case .bottom: isDrawnReversed ? 0 : lastIndex
        }
        return min(max(target, 0), lastIndex)
    }
}
