/**
 * File: FileUndoBar.swift
 * -----------------------
 * Layer: UI
 * Description: The bar at the bottom of the phone's file list and of the iPad's sidebar that says what was just deleted, moved or renamed and
 *              offers Undo. It leaves after a few seconds or when the list is scrolled, as Mail's Undo does, and stays
 *              while VoiceOver's focus is on it.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 21/12/2026
 */

import SwiftUI

/// The undo offer of the file list. A new offer replaces the old one, and a screen reader hears it.
struct FileUndoBar: View {
    let model: FileUndoModel
    let undo: () -> Void
    @AccessibilityFocusState private var isAccessibilityFocused: Bool

    var body: some View {
        ZStack {
            if let offer = model.offer {
                HStack(spacing: 12) {
                    Text(offer.message)
                        .font(.subheadline)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // The fingertip-sized area is the button's own, so a finger anywhere in it takes the change back.
                    Button(action: undo) {
                        Text("Undo")
                            .fontWeight(.semibold)
                            .frame(minWidth: GraphiteChrome.minimumTarget, minHeight: GraphiteChrome.minimumTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityHint("Takes the last change back")
                }
                .padding(.horizontal, 16)
                .accessibilityElement(children: .contain)
                .accessibilityFocused($isAccessibilityFocused)
                .id(offer.id)
                .transition(GraphiteMotion.slide(from: .bottom).combined(with: .opacity))
                .onAppear { AccessibilityNotification.Announcement(offer.message + ". Undo is available.").post() }
            }
        }
        .animation(GraphiteMotion.animation(for: .surface), value: model.offer?.id)
        // Only when an offer arrives: one that leaves by itself (its time, a scroll) is no commit. A new note opens over the
        // list, so `CommitFeedback` plays its haptic.
        .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: model.offer) { previousOffer, newOffer in
            guard let newOffer, newOffer.id != previousOffer?.id else { return false }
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
