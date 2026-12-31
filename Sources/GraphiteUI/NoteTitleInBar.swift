/**
 * File: NoteTitleInBar.swift
 * --------------------------
 * Layer: UI
 * Description: The note's name in the iPhone's navigation bar once the title above its text has scrolled away, as the
 *              large title of Settings moves up into the bar. The name still shows once: in the note, or in the bar.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
import Observation
import GraphiteCore

/// Which note of a window has its title scrolled out of sight. The note's views report every offset; the bar hears only
/// of a title leaving or coming back, so scrolling updates no view.
@MainActor @Observable
final class NoteTitleInBar {
    private(set) var scrolledAwayNote: VaultPath?
    /// How far down its content each reading view's title ends.
    @ObservationIgnored private var readingTitleBottoms: [VaultPath: CGFloat] = [:]

    /// The title of `note` ends `titleBottom` points down the content, and the view's visible part now starts
    /// `visibleTop` points down it.
    func follow(note: VaultPath, visibleTop: CGFloat, titleBottom: CGFloat) {
        if visibleTop >= titleBottom {
            if scrolledAwayNote != note { scrolledAwayNote = note }
        } else if scrolledAwayNote == note {
            scrolledAwayNote = nil
        }
    }

    func recordReadingTitle(bottom: CGFloat, of note: VaultPath) {
        readingTitleBottoms[note] = bottom
    }

    /// The reading view's note was renamed or moved: its title is where it was.
    func renameReading(from earlierNote: VaultPath, to note: VaultPath) {
        guard readingTitleBottoms[note] == nil, let titleBottom = readingTitleBottoms.removeValue(forKey: earlierNote) else { return }
        readingTitleBottoms[note] = titleBottom
        if scrolledAwayNote == earlierNote { scrolledAwayNote = note }
    }

    /// The reading view of `note` has scrolled to `visibleTop`; nothing is known before its title is laid out.
    func followReading(note: VaultPath, visibleTop: CGFloat) {
        guard let titleBottom = readingTitleBottoms[note] else { return }
        follow(note: note, visibleTop: visibleTop, titleBottom: titleBottom)
    }
}

extension EnvironmentValues {
    /// Nil but in an iPhone's window, the one whose bar names no note while the note names itself.
    @Entry var noteTitleInBar: NoteTitleInBar? = nil
}
