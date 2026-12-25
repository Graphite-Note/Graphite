/**
 * File: NoteViewArrival.swift
 * ---------------------------
 * Layer: UI
 * Description: A switch between reading and writing without a blink: the view left stays on screen until the one
 *              switched to has its text in place and its pictures drawn, and the two then change in one update.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import GraphiteCore
import SwiftUI

/// The view a note leaves, kept on screen while the view it goes to is built out of sight. The editor came on screen at
/// the place it had before and moved a few frames later, the reading view was blank for the 0.2 s its blocks take, and a
/// picture or a PDF was an empty box at first in both.
@MainActor @Observable
final class NoteViewArrival {
    /// The view the note left, while it is still the one on screen; nil once the view switched to is. Stored before it is
    /// told, as `MarkdownSession.viewMode` is: SwiftUI can draw the pane from inside the notice.
    var viewStillShown: NoteViewMode? {
        access(keyPath: \.viewStillShown)
        return storedViewStillShown
    }
    @ObservationIgnored private var storedViewStillShown: NoteViewMode?
    /// The note's pictures and PDFs that are not drawn yet.
    @ObservationIgnored private let undrawnContent: UndrawnNoteContent
    @ObservationIgnored private var isTextPlaced = false
    @ObservationIgnored private var arrival: Task<Void, Never>?
    @ObservationIgnored private let clock: any ApplicationClock

    /// How often the view out of sight is looked at: about a frame.
    static let checkInterval = Duration.milliseconds(16)
    /// How many looks in a row must find everything drawn: the blocks of a view just placed appear a frame after its text.
    static let drawnChecksNeeded = 2
    /// The longest the view left stays while the other has no text in place. Past it the other shows as far as it is.
    static let longestWaitForText = Duration.seconds(2)
    /// The longest the view left stays for pictures once the text is in place: a large PDF does not hold up the switch.
    static let longestWaitForPictures = Duration.milliseconds(400)

    init(undrawnContent: UndrawnNoteContent, clock: any ApplicationClock) {
        self.undrawnContent = undrawnContent
        self.clock = clock
    }

    /// Whether the reading view, rather than the editor, is the one on screen in a note whose view is `mode`.
    func showsReadingView(in mode: NoteViewMode) -> Bool { (viewStillShown ?? mode) == .reading }

    /// The editor's mode in a note whose view is `mode`, nil when the note has no editor on screen or arriving. An editor
    /// left for the reading view keeps the mode it had, so nothing in it changes while it is still shown.
    func editorMode(in mode: NoteViewMode) -> NoteViewMode? {
        if mode != .reading { return mode }
        return viewStillShown == .reading ? nil : viewStillShown
    }

    /// Whether the editor is on screen only until the reading view, which the note switched to, has arrived.
    var isEditorLeaving: Bool { viewStillShown.map { mode in mode != .reading } ?? false }

    /// Whether a switch to `mode` goes back to the view that is still on screen, before the other one was ever shown.
    func isReturn(to mode: NoteViewMode) -> Bool {
        guard let viewStillShown else { return false }
        return (viewStillShown == .reading) == (mode == .reading)
    }

    /// Keeps the view in `mode` on screen until the other has arrived, or the longest wait is over.
    func keep(_ mode: NoteViewMode) {
        arrival?.cancel()
        isTextPlaced = false
        show(mode)
        arrival = Task { [weak self, clock] in
            let start = clock.now
            var textPlacedAt: Duration?
            var drawnChecks = 0
            while drawnChecks < Self.drawnChecksNeeded {
                do { try await clock.sleep(for: Self.checkInterval) } catch { return } // Cancelled: another switch took over.
                guard let self else { return }
                let now = clock.now
                if self.isTextPlaced, textPlacedAt == nil { textPlacedAt = now }
                guard let textPlacedAt else {
                    if now - start >= Self.longestWaitForText { break }
                    continue
                }
                drawnChecks = self.undrawnContent.isEmpty ? drawnChecks + 1 : 0
                if now - textPlacedAt >= Self.longestWaitForPictures { break }
            }
            self?.end()
        }
    }

    /// The reading view or the editor has its text where it starts. Told by the view that is leaving, it means nothing.
    func textIsPlaced(inReadingView isReadingView: Bool) {
        guard let viewStillShown, (viewStillShown == .reading) != isReadingView else { return }
        isTextPlaced = true
    }

    /// Shows the view of the note's mode alone: it has arrived, or the note went back to it.
    func end() {
        arrival?.cancel()
        arrival = nil
        guard viewStillShown != nil else { return }
        // A cut: the text is at the same place in both views, and a fade would show one through the other.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { show(nil) }
    }

    private func show(_ mode: NoteViewMode?) {
        storedViewStillShown = mode
        withMutation(keyPath: \.viewStillShown) {}
    }
}

/// The parts of a note on screen that show an empty box for now: a picture being decoded, a PDF being opened or whose
/// page PDFKit has not drawn. Each says so itself and leaves when it goes off screen.
@MainActor
final class UndrawnNoteContent {
    private var isUndrawnByPart: [UUID: @MainActor () -> Bool] = [:]

    var isEmpty: Bool { !isUndrawnByPart.values.contains { isUndrawn in isUndrawn() } }

    func follow(_ part: UUID, isUndrawn: @escaping @MainActor () -> Bool) { isUndrawnByPart[part] = isUndrawn }
    func forget(_ part: UUID) { isUndrawnByPart[part] = nil }
}

extension View {
    /// Tells the note whether this part of it is still an empty box, for a switch of view to wait for it.
    /// - Parameter isUndrawn: Asked while the switch waits, for a part whose drawing SwiftUI does not know of.
    func tellsNoteWhileUndrawn(_ isLoading: Bool, orWhile isUndrawn: @escaping @MainActor () -> Bool = { false }) -> some View {
        modifier(UndrawnContentReport(isLoading: isLoading, isUndrawn: isUndrawn))
    }

    /// A note's view that `isShown` leaves in place but out of sight and out of reach, as the one leaving or arriving in a
    /// switch (`NoteViewArrival`).
    func arrivingOutOfSight(isShown: Bool) -> some View {
        opacity(isShown ? 1 : 0).allowsHitTesting(isShown).accessibilityHidden(!isShown).transition(.identity)
    }
}

private struct UndrawnContentReport: ViewModifier {
    let isLoading: Bool
    let isUndrawn: @MainActor () -> Bool
    @Environment(\.noteBlockViews) private var noteViews
    @State private var part = UUID()

    func body(content: Content) -> some View {
        content
            // Appears again with every return of a view kept off screen.
            .onAppear { follow() }
            .onChange(of: isLoading) { follow() }
            .onDisappear { noteViews?.undrawnContent.forget(part) }
    }

    private func follow() {
        let isLoading = isLoading, isUndrawn = isUndrawn
        noteViews?.undrawnContent.follow(part) { isLoading || isUndrawn() }
    }
}
