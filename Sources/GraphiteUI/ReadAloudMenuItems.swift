/**
 * File: ReadAloudMenuItems.swift
 * ------------------------------
 * Layer: UI
 * Description: Read Aloud's commands in the Mac's menu bar, under Tools: play or pause, stop, and a sentence or a section
 *              (a page in a PDF) back or forward, as the floating player's buttons do.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import SwiftUI

/// What Read Aloud's menu offers, from where reading is. Pure values.
struct ReadAloudMenuState: Equatable {
    var hasDocument = false
    var isSpeaking = false
    var isPreparing = false
    var isReadingPDF = false
    var canMoveToPreviousSentence = false
    var canMoveToNextSentence = false
    var canSkipBackward = false
    var canSkipForward = false

    var playPauseTitle: String { isSpeaking ? "Pause" : "Play" }
    var canPlayOrPause: Bool { hasDocument && !isPreparing }
    var previousSectionTitle: String { isReadingPDF ? "Previous Page" : "Previous Section" }
    var nextSectionTitle: String { isReadingPDF ? "Next Page" : "Next Section" }
    /// A sentence back reaches the previous section's last one at a section's start, as the player's button does.
    var canGoToPreviousSentence: Bool { hasDocument && (canMoveToPreviousSentence || canSkipBackward) }
    var canGoToNextSentence: Bool { hasDocument && (canMoveToNextSentence || canSkipForward) }
}

#if os(macOS)
/// The Read Aloud submenu of the Tools menu, for the reading of the focused window. Dimmed, with its items, while nothing is
/// read, as a Mac menu keeps what it offers in view.
struct ReadAloudMenuItems: View {
    let reader: ReadAloudController?
    let navigator: ReadAloudNavigator?

    private var state: ReadAloudMenuState {
        guard let reader, let navigator else { return ReadAloudMenuState() }
        let skip = navigator.canSkipSection
        return ReadAloudMenuState(hasDocument: reader.session.document != nil, isSpeaking: reader.session.state == .speaking,
                                  isPreparing: reader.isPreparing, isReadingPDF: reader.readingPDF != nil,
                                  canMoveToPreviousSentence: reader.session.canMoveToPreviousSentence,
                                  canMoveToNextSentence: reader.session.canMoveToNextSentence,
                                  canSkipBackward: skip.backward, canSkipForward: skip.forward)
    }

    var body: some View {
        let state = state
        Menu("Read Aloud") {
            Button(state.playPauseTitle) {
                guard let session = reader?.session else { return }
                if session.state == .speaking { session.pause() } else { session.play() }
            }
            .disabled(!state.canPlayOrPause)
            Button("Stop") { navigator?.stopAndRewind() }
                .disabled(!state.hasDocument)
            Divider()
            Button("Previous Sentence") { reader?.session.moveToPreviousSentence() }
                .disabled(!state.canGoToPreviousSentence)
            Button("Next Sentence") { reader?.session.moveToNextSentence() }
                .disabled(!state.canGoToNextSentence)
            Button(state.previousSectionTitle) { navigator?.skipSection(forward: false) }
                .disabled(!state.hasDocument || !state.canSkipBackward)
            Button(state.nextSectionTitle) { navigator?.skipSection(forward: true) }
                .disabled(!state.hasDocument || !state.canSkipForward)
        }
    }
}
#endif
