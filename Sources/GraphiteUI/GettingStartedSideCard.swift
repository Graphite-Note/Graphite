/**
 * File: GettingStartedSideCard.swift
 * ----------------------------------
 * Layer: UI
 * Description: The getting-started tour's steps as a card beside the bars, where the system stands them on the side.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI
import TipKit

/// The tour's step as a card at the top of the note, beside the side column. The system draws the column's buttons and
/// says nothing about where they are, so the card has no arrow: it shows the symbol the button has.
private struct GettingStartedSideCard: ViewModifier {
    /// The view of the note, whose symbol the column's one view button shows. Nil in the pane of a split that the
    /// column's buttons are not about.
    let mode: NoteViewMode?
    @Environment(\.sideBarsEdge) private var sideBarsEdge
    @Environment(\.gettingStartedScreen) private var screen
    @AppStorage(GettingStartedTour.roundKey) private var round = 0
    /// As wide as a popover, so its sentences keep the lines they have there.
    private static let maximumWidth: CGFloat = 340

    func body(content: Content) -> some View {
        content.overlay(alignment: sideBarsEdge == .leading ? .topLeading : .topTrailing) {
            if sideBarsEdge != nil, let mode, GettingStartedTour.isConfigured {
                ForEach(GettingStartedStep.steps(for: screen), id: \.self) { step in
                    let tip = GettingStartedTip(step: step, round: round, screen: screen, shownView: mode)
                    // The rule shows one at a time; the others take no room.
                    TipView(tip.shown(inThisLaunch: GettingStartedTour.showsInThisLaunch)) { action in
                        GettingStartedTour.perform(action.id, at: step, on: screen)
                    }
                    .endsGettingStartedTourWhenClosed(tip)
                }
                .frame(maxWidth: Self.maximumWidth)
                .padding()
                .startsGettingStartedTour()
            }
        }
    }
}

extension View {
    /// The tour's steps beside the note where the bars stand on the side; nothing with the bars at the top.
    func gettingStartedSideCard(mode: NoteViewMode?) -> some View {
        modifier(GettingStartedSideCard(mode: mode))
    }
}
