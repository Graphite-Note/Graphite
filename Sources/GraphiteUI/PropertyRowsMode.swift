/**
 * File: PropertyRowsMode.swift
 * ----------------------------
 * Layer: UI
 * Description: How the phone's Properties panel shows its rows in Live Preview: calm as in Reading, or one row tapped and
 *              showing its remove buttons, its + and its editing.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 14/12/2026
 */

import Foundation

/// The phone's rows, one mode for the whole panel. A property is moved by holding its name and dragging it, in any mode
/// (`PropertyRowReordering`).
enum PropertyRowsMode: Equatable {
    /// Every row as Reading shows it: chips without ×, no + after a list, no grips. A tap on a row edits it.
    case calm
    /// The row of this property shows its × buttons, its + and its fields; the others stay calm.
    case editing(key: String)

    /// How the row of `key` shows.
    func presentation(of key: String) -> PropertyRowPresentation {
        switch self {
        case .calm: .calm
        case .editing(let editedKey): editedKey == key ? .editing : .calm
        }
    }

    /// A tap on a row, or its field taking the keyboard: that row is edited, the one edited before is calm again.
    func activating(_ key: String) -> PropertyRowsMode { .editing(key: key) }

    /// A touch outside the panel: the row edited goes calm.
    var calmed: PropertyRowsMode { .calm }
}

/// How one row of the phone's panel shows (`PropertyRowsMode.presentation(of:)`).
enum PropertyRowPresentation: Equatable {
    case calm
    case editing

    /// The × of each chip and the + after a list.
    var showsEditingControls: Bool { self == .editing }
}
