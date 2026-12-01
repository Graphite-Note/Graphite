/**
 * File: FileUndoBar.swift
 * -----------------------
 * Layer: UI
 * Description: The bar at the bottom of the phone's file list that says what was just deleted, moved or renamed and
 *              offers Undo. It has no timer: it stays until the next action, as Mail's Undo Send does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI

/// The undo offer of the file list. A new offer replaces the old one, and a screen reader hears it.
struct FileUndoBar: View {
    let model: FileUndoModel
    let undo: () -> Void

    var body: some View {
        ZStack {
            if let offer = model.offer {
                HStack(spacing: 12) {
                    Text(offer.message)
                        .font(.subheadline)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Undo", action: undo)
                        .fontWeight(.semibold)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityHint("Takes the last change back")
                }
                .padding(.horizontal, 16)
                .accessibilityElement(children: .contain)
                .id(offer.id)
                .transition(GraphiteMotion.slide(from: .bottom).combined(with: .opacity))
                .onAppear { AccessibilityNotification.Announcement(offer.message + ". Undo is available.").post() }
            }
        }
        .animation(GraphiteMotion.animation(for: .surface), value: model.offer?.id)
        .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: model.offer?.id)
    }
}
