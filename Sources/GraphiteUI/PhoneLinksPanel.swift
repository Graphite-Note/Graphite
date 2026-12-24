/**
 * File: PhoneLinksPanel.swift
 * ---------------------------
 * Layer: UI
 * Description: Links and Outline on an iPhone: a sheet in a phone's width, and a panel beside the note on iPhone Duo's
 *              open display, on its own side of the fold.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// The iPad and the Mac show these panels in the system's inspector. On iPhone Duo that freezes the app for good: with an
/// inspector in a split view, shown or not, and its sidebar shown, turning the partly folded device leaves UIKit solving
/// the columns' layout without end, and iOS ends the app (seen in the simulator, iOS 27.2, 2026-12-24, and in an app of
/// thirty lines without Graphite's code). An iPhone cannot tell beforehand whether it folds, so none of them has the
/// inspector.
///
/// The note stays the same view with the panel shown and without it, folded and open, so its editor is not built again.
struct PhoneLinksPanel<Panels: View>: ViewModifier {
    @Binding var isPresented: Bool
    @ViewBuilder let panels: () -> Panels
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Where the panel stands, measured only when it changes.
    @State private var place = TrailingPanelPlace(widthPoints: 0, gapPoints: 0)
    /// The sheet's own state. SwiftUI writes a sheet's end through the binding the sheet was shown with, about half a second
    /// after the device opens; written to `isPresented`, that closed the panel which had just taken the sheet's place.
    @State private var showsSheet = false

    private var isSheet: Bool { horizontalSizeClass == .compact }

    func body(content: Content) -> some View {
        HStack(spacing: 0) {
            content
            if isPresented && !isSheet {
                panels()
                    .environment(\.closesLinksPanelBesideNote, ClosesLinksPanelBesideNote { isPresented = false })
                    .frame(width: place.widthPoints)
                    // One surface from the tabs to the display's edge, under the bars where they stand on that side.
                    #if canImport(UIKit)
                    .background { Color(uiColor: .systemGroupedBackground).ignoresSafeArea() }
                    #endif
                    .overlay(alignment: .leading) { Divider().ignoresSafeArea() }
                    .padding(.leading, place.gapPoints)
            }
        }
        .onGeometryChange(for: TrailingPanelPlace.self) { geometry in
            DisplayFoldLayout.trailingPanelPlace(availableWidthPoints: geometry.size.width, divisions: DisplayFolds.activeDivisions(in: geometry))
        } action: { newPlace in place = newPlace }
        .onChange(of: isPresented && isSheet, initial: true) { _, needsSheet in showsSheet = needsSheet }
        // Put away by hand. The device opened with the sheet up is no sheet any more: the panel goes on beside the note.
        .onChange(of: showsSheet) { _, isSheetShown in if !isSheetShown && isSheet { isPresented = false } }
        .sheet(isPresented: $showsSheet) { panels() }
    }
}

/// Closes the panel beside the note. Its rows leave it open, as the note they lead to is in view.
struct ClosesLinksPanelBesideNote {
    let close: () -> Void
    func callAsFunction() { close() }
}

extension EnvironmentValues {
    /// Set in the panel beside the note, nil in a sheet and in the system's inspector, which `dismiss` closes.
    @Entry var closesLinksPanelBesideNote: ClosesLinksPanelBesideNote? = nil
}
