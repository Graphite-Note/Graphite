/**
 * File: NoteViewModeSwitch.swift
 * ------------------------------
 * Layer: UI
 * Description: A note's view mode and where its views start after a switch between reading and writing.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

/// Where a view of the note starts after a switch from another view.
enum NoteViewStart: Equatable {
    /// The text the other view showed, where it showed it.
    case shownText(NoteViewSwitchSnapshot)
    /// The line of a character at the top, 0 is the note's top.
    case location(Int)
}

/// What a switch of view mode changed.
enum NoteViewModeChange: Equatable {
    case unchanged
    /// Between Live Preview and source mode.
    case changedWhileWriting
    case enteredReading
    /// Back to the view still on screen, before the one switched to had come: it stays where it is.
    case returnedToShownView
    /// From the reading view to writing, with the character at the reading view's top, where the editor starts; nil at
    /// the note's top.
    case leftReading(topLocation: Int?)
}

/// A note's view mode, with the places its views start at after a switch: the reading view at the line that was at the
/// top of the editor, the editor at the character that was at the top of the reading view. Each place is taken once.
struct NoteViewModeSwitch {
    private(set) var mode: NoteViewMode = .livePreview
    /// Whether the reading view, about to be shown, starts at the line that was at the top of the editor rather than where
    /// it was itself. The editor records that line as it goes off screen, after the switch.
    private var readingStartsWhereEditorWas = false
    /// Where the editor, about to be shown, starts: the character that was at the top of the reading view.
    private var pendingEditingLocation: Int?
    /// What the view left showed, for the view about to be shown to show it where it was.
    private var shownText: NoteViewSwitchSnapshot?

    /// Switches to `newMode`. `readingTopLocation` is asked only when the switch leaves the reading view, `shownText`
    /// when it enters or leaves it.
    mutating func switchMode(to newMode: NoteViewMode, readingTopLocation: () -> Int?,
                             shownText: () -> NoteViewSwitchSnapshot? = { nil }) -> NoteViewModeChange {
        let oldMode = mode
        mode = newMode
        guard newMode != oldMode else { return .unchanged }
        guard (oldMode == .reading) != (newMode == .reading) else { return .changedWhileWriting }
        self.shownText = shownText()
        if newMode == .reading {
            readingStartsWhereEditorWas = true
            return .enteredReading
        }
        let topLocation = readingTopLocation()
        pendingEditingLocation = topLocation ?? 0
        return .leftReading(topLocation: topLocation)
    }

    /// Switches back to `newMode`, whose view never left the screen: the places taken for the view that did not come go.
    mutating func returnToShownView(_ newMode: NoteViewMode) -> NoteViewModeChange {
        mode = newMode
        readingStartsWhereEditorWas = false
        pendingEditingLocation = nil
        shownText = nil
        return .returnedToShownView
    }

    /// Sets whether the reading view about to be shown starts where the editor was, as when a note reopens at its place.
    mutating func startsReadingWhereEditorWas(_ startsThere: Bool) {
        readingStartsWhereEditorWas = startsThere
        shownText = nil
    }

    /// Whether the reading view about to be shown starts at the text the editor showed, which it places once its blocks
    /// are laid out: it is hidden until then, so the text is not seen at another place first.
    var readingStartsAtShownText: Bool { readingStartsWhereEditorWas && shownText != nil }

    /// Where the reading view starts, once, after the note switched from writing: the editor's text where it showed it,
    /// else the line at `editorTopLocation`, nil keeps the reading view's own place.
    mutating func takeReadingStart(editorTopLocation: Int?) -> NoteViewStart? {
        guard readingStartsWhereEditorWas else { return nil }
        defer {
            readingStartsWhereEditorWas = false
            shownText = nil
        }
        return shownText.map(NoteViewStart.shownText) ?? .location(editorTopLocation ?? 0)
    }

    /// Where the editor starts, once, after the note switched from reading: the reading view's text where it showed it,
    /// else the line of the character at its top.
    mutating func takeEditingStart() -> NoteViewStart? {
        guard let pendingEditingLocation else { return nil }
        defer {
            self.pendingEditingLocation = nil
            shownText = nil
        }
        return shownText.map(NoteViewStart.shownText) ?? .location(pendingEditingLocation)
    }
}
