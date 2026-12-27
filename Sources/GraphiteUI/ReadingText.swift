/**
 * File: ReadingText.swift
 * -----------------------
 * Layer: UI
 * Description: The text a note's reading view shows, which follows typing in another place of the note once it pauses.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// The note's text as its reading view is given it. A letter typed in another place of the note, the other half of a
/// split or another window, changes the note's text at once, but the reading view draws it only after a pause. The pane
/// read the text itself, so each letter updated the pane, its toolbar and every paragraph on screen with nothing new to
/// show: 10 ms of the main thread a letter in a long note on the iPad, and nearly every one came a frame late.
@MainActor @Observable
final class ReadingText {
    /// How long typing in the other place must pause.
    static let typingPause = Duration.milliseconds(150)

    private(set) var text: ExactText
    @ObservationIgnored private let clock: any ApplicationClock
    @ObservationIgnored private var pauseWait: Task<Void, Never>?

    init(_ text: ExactText, clock: any ApplicationClock) {
        self.text = text; self.clock = clock
    }

    /// Shows `newText` now, in place of any text that waits.
    func show(_ newText: ExactText) {
        pauseWait?.cancel(); pauseWait = nil
        if text != newText { text = newText }
    }

    /// Shows `newText` once no other text has come for `typingPause`.
    func showOnceTypingPauses(_ newText: ExactText) {
        pauseWait?.cancel()
        pauseWait = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.typingPause) } catch { return } // Cancelled: a newer text took its place.
            guard !Task.isCancelled else { return }
            self?.show(newText)
        }
    }
}
