/**
 * File: FileUndoBar.swift
 * -----------------------
 * Layer: UI
 * Description: The bar at the bottom of the phone's file list and of the iPad's sidebar that says what was just deleted, moved or renamed and
 *              offers Undo. It leaves after a few seconds, when the list is scrolled or when it is pushed down, as Mail's Undo does, and stays
 *              while VoiceOver's focus is on it.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 30/12/2026
 */

import SwiftUI

/// The undo offer of the file list. A new offer replaces the old one, and a screen reader hears it.
struct FileUndoBar: View {
    let model: FileUndoModel
    /// The offers this bar shows: the list's shows every one, the one over a new note only that note's.
    var shows: (FileUndoOffer) -> Bool = { _ in true }
    /// The bar over a note stands in a capsule of its own over the page; of a new note it says nothing by itself: the list's bar has.
    var isOverNote = false
    let undo: () -> Void
    @AccessibilityFocusState private var isAccessibilityFocused: Bool
    @State private var isSwipingBar = false

    private var shownOffer: FileUndoOffer? {
        guard let offer = model.offer, shows(offer) else { return nil }
        return offer
    }

    private var undoButton: some View {
        // The fingertip-sized area is the button's own, so a finger anywhere in it takes the change back.
        Button { if !isSwipingBar { undo() } } label: {
            Text("Undo")
                .fontWeight(.semibold)
                .frame(minWidth: GraphiteChrome.minimumTarget, minHeight: GraphiteChrome.minimumTarget)
                .contentShape(Rectangle())
        }
        .accessibilityHint("Takes the last change back")
    }

    var body: some View {
        ZStack {
            if let offer = shownOffer {
                HStack(spacing: 12) {
                    Text(offer.message)
                        .font(.subheadline)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    undoButton
                }
                .padding(.horizontal, 16)
                .modifier(FileUndoBarCapsule(isShown: isOverNote))
                .accessibilityElement(children: .contain)
                .accessibilityFocused($isAccessibilityFocused)
                .swipeToDismiss(toward: .bottom, contentIdentity: offer.id, isSwiping: $isSwipingBar) { model.leaveBecauseSwipedAway(offer.id) }
                .id(offer.id)
                .transition(GraphiteMotion.slide(from: .bottom).combined(with: .opacity))
                .onAppear {
                    if isOverNote, case .newNote = offer.action { return }
                    AccessibilityNotification.Announcement(offer.message + ". Undo is available.").post()
                }
            }
        }
        .animation(GraphiteMotion.animation(for: .surface), value: shownOffer?.id)
        // The swiped content can leave before it says that the swipe is over.
        .onChange(of: shownOffer?.id) { isSwipingBar = false }
        // Only when an offer arrives: one that leaves by itself (its time, a scroll) is no commit. A new note opens over the
        // list, so `CommitFeedback` plays its haptic.
        .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: model.offer) { previousOffer, newOffer in
            guard let newOffer, shows(newOffer), newOffer.id != previousOffer?.id else { return false }
            if case .newNote = newOffer.action { return false }
            return true
        }
        .onAppear { model.leaveIfDue() }
        .onChange(of: isAccessibilityFocused) { _, isFocused in model.setHeldByAccessibilityFocus(isFocused) }
        // Waits out the offer's time, again when VoiceOver's focus lets it go; a list that comes back after the time
        // passed takes the offer away as it shows.
        .task(id: "\(model.offer?.id.uuidString ?? "")|\(model.isHeldByAccessibilityFocus)") {
            try? await model.leaveWhenDue() // Cancelled: the bar left the screen or the offer changed; it is asked again then.
        }
    }
}

/// The capsule of the bar that stands over a page rather than in the list's own bar.
private struct FileUndoBarCapsule: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        if isShown {
            // No wider than a phone: on the iPad and the Mac, Undo then stays beside its sentence.
            content.frame(maxWidth: 420).background(.regularMaterial, in: Capsule()).padding(.horizontal, 16).padding(.bottom, 8)
        } else {
            content
        }
    }
}

extension WorkspaceModel {
    /// Whether the offer puts back a picture taken out of the note in front, or gives one its name back. While the picture is
    /// viewed, the viewer over the note has the offer itself (`PictureRenameUndoBar`).
    func isOfferForPictureOfOpenNote(_ offer: FileUndoOffer) -> Bool {
        guard viewedPicture == nil, let note = offer.note else { return false }
        return note == selection
    }

    /// Whether the offer takes back the note in front, just made and still empty.
    func isOfferForEmptyOpenNote(_ offer: FileUndoOffer) -> Bool {
        guard case .newNote(let path) = offer.action, path == selection, let session = markdownSession, session.path == path else { return false }
        return session.text.isEmpty
    }
}

/// Takes the Undo bar away when a finger scrolls the list, as Mail's does; a scroll the list makes itself (revealing the
/// open note) leaves it.
struct FileUndoBarLeavesOnScroll: ViewModifier {
    let isEnabled: Bool
    let model: FileUndoModel

    func body(content: Content) -> some View {
        content.onScrollPhaseChange { _, phase in
            if isEnabled, phase == .interacting, model.offer != nil { model.leaveBecauseTheListScrolled() }
        }
    }
}

/// Undo of a picture just removed from the note in front, deleted from it or renamed, on every device: a picture taken away by
/// accident comes back with one tap where it was.
struct PictureUndoBar: View {
    let model: FileUndoModel
    /// Whether an offer is for a picture of the note in front.
    let shows: (FileUndoOffer) -> Bool
    let undo: () async -> Void

    var body: some View {
        FileUndoBar(model: model, shows: shows, isOverNote: true) { Task { await undo() } }
    }
}
