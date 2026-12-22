/**
 * File: PaletteKeyPress.swift
 * ---------------------------
 * Layer: UI
 * Description: The keys a palette carries out itself: Return, with where it opens the chosen file, and the moves through the rows.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

/// Return pressed in a palette, and where it opens the chosen file: nil as Return does, else as ⌘Return or ⌥⌘Return do.
struct PaletteSubmission: Equatable {
    let placement: TabPlacement?
}

/// A key pressed in a palette's field that the palette carries out, not the field.
enum PaletteKeyPress: Equatable {
    case move(PaletteKeyMove)
    case submit(PaletteSubmission)
}

/// A submission made while the results are still for an earlier query: it waits for those of what was typed.
struct PaletteSubmissionQueue {
    private var waiting: (submission: PaletteSubmission, query: String)?

    /// Returns what to carry out now; nil when it waits for the results of `query`.
    mutating func submit(_ submission: PaletteSubmission, query: String, isUpdating: Bool) -> PaletteSubmission? {
        waiting = isUpdating ? (submission: submission, query: query) : nil
        return isUpdating ? nil : submission
    }

    /// Returns what waited for the results of `query`, which have arrived, once. Return pressed before more was typed is
    /// dropped: it opened, or made, whatever came first for words it was not pressed on.
    mutating func takeWaiting(for query: String) -> PaletteSubmission? {
        defer { waiting = nil }
        return waiting?.query == query ? waiting?.submission : nil
    }
}
