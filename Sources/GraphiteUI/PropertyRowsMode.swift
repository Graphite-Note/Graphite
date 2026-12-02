/**
 * File: PropertyRowsMode.swift
 * ----------------------------
 * Layer: UI
 * Description: How the phone's Properties panel shows its rows in Live Preview: calm as in Reading, one row tapped and
 *              showing its remove buttons, its + and its editing, or every row with its reorder grip while rearranging.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import Foundation

/// The phone's rows, one mode for the whole panel: a row being edited and rearranging cannot happen together.
enum PropertyRowsMode: Equatable {
    /// Every row as Reading shows it: chips without ×, no + after a list, no grips. A tap on a row edits it.
    case calm
    /// The row of this property shows its × buttons, its + and its fields; the others stay calm.
    case editing(key: String)
    /// Every row shows its reorder grip, until Done.
    case rearranging

    /// How the row of `key` shows.
    func presentation(of key: String) -> PropertyRowPresentation {
        switch self {
        case .calm: .calm
        case .editing(let editedKey): editedKey == key ? .editing : .calm
        case .rearranging: .rearranging
        }
    }

    /// A tap on a row, or its field taking the keyboard: that row is edited, the one edited before is calm again.
    /// Rearranging stays until Done, so a row touched to be dragged is not opened.
    func activating(_ key: String) -> PropertyRowsMode {
        switch self {
        case .calm, .editing: .editing(key: key)
        case .rearranging: .rearranging
        }
    }

    /// A touch outside the panel: the row edited goes calm. Rearranging stays until Done.
    var calmed: PropertyRowsMode {
        switch self {
        case .calm, .editing: .calm
        case .rearranging: .rearranging
        }
    }
}

/// How one row of the phone's panel shows (`PropertyRowsMode.presentation(of:)`).
enum PropertyRowPresentation: Equatable {
    case calm
    case editing
    case rearranging

    /// The × of each chip and the + after a list.
    var showsEditingControls: Bool { self == .editing }
    /// The reorder grip at the row's end.
    var showsReorderGrip: Bool { self == .rearranging }
}
