/**
 * File: PropertyEntryRequest.swift
 * --------------------------------
 * Layer: UI
 * Description: What the Properties panel of a note is asked to do from outside it or across its own rebuilds: open a
 *              new property's name field (Add Property), then put the keyboard on the value of the property just named;
 *              and which row is being edited on the phone or swiped open (`PropertyRowsMode`).
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import Observation

/// Kept by the note's session, so a request survives the panel being drawn again after the note's text changed.
@MainActor @Observable
final class PropertyEntryRequest {
    /// What Add Property asked the panel for.
    struct NameRequest: Equatable {
        /// Add Property made the frontmatter for this property; it goes again if the name is left unwritten.
        let madeFrontmatter: Bool
    }

    /// Set by Add Property; the panel takes it, opens and shows the name field with the keyboard on it.
    private(set) var nameRequest: NameRequest?
    /// The property whose value takes the keyboard next; the row of that name takes it.
    private(set) var valueKey: String?

    func requestName(madeFrontmatter: Bool) { nameRequest = NameRequest(madeFrontmatter: madeFrontmatter) }

    /// A request no panel will take, as when the property is typed as YAML instead.
    func cancelNameRequest() { nameRequest = nil }

    /// The request, once.
    func takeNameRequest() -> NameRequest? {
        defer { nameRequest = nil }
        return nameRequest
    }

    /// The text the value's field starts with, such as `[[` for a link, so the notes to link to are listed at once.
    private(set) var valueStartingText = ""
    /// The property just added from the panel: left empty, it goes again when its field loses the keyboard.
    private(set) var newlyAddedKey: String?

    func requestValue(of key: String, startingWith startingText: String = "") {
        valueKey = key
        valueStartingText = startingText
        newlyAddedKey = key
    }

    /// True once, for the row of the property asked for.
    func takeValueRequest(for key: String) -> Bool {
        guard valueKey == key else { return false }
        valueKey = nil
        return true
    }

    /// True once, for the property just added, when its field loses the keyboard: the row then removes it if it is
    /// still empty.
    func takeNewlyAdded(_ key: String) -> Bool {
        guard newlyAddedKey == key else { return false }
        newlyAddedKey = nil
        return true
    }

    /// How the phone's rows show: calm, or one being edited. Kept here so a row stays open while
    /// the panel is drawn again after each edit of the note.
    private(set) var rowsMode = PropertyRowsMode.calm

    /// The row a tap or a field's keyboard opened, closing the one open before.
    func activateRow(_ key: String) { setRowsMode(rowsMode.activating(key)) }

    /// A swipe left the row of `key` open, with Remove beside it; the row edited or open before is calm again.
    func openSwipedRow(_ key: String) { setRowsMode(.swipedOpen(key: key)) }

    /// A touch on the note outside the panel: the open row goes calm.
    func calmRows() { setRowsMode(rowsMode.calmed) }

    /// Closes the row swiped open, if one is. A row being edited stays so: a tap on it can start that just before this.
    func closeSwipedRow() {
        if rowsMode.swipedOpenKey != nil { rowsMode = .calm }
    }

    /// Sets the mode only when it changes, so touches that change nothing redraw nothing.
    private func setRowsMode(_ mode: PropertyRowsMode) {
        if rowsMode != mode { rowsMode = mode }
    }
}
