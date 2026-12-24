/**
 * File: PhoneSideBar.swift
 * ------------------------
 * Layer: UI
 * Description: The iPhone's bottom bar where the system stands bars on the side: Links and Outline, Find Note, the
 *              open tabs and New Note as items of the system's own bar.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import SwiftUI

/// What `PhoneBottomBar` offers, on iPhone Duo's closed display. The system's side column has room for it below the note's
/// own buttons, where a bar over the text covered two lines of the note beside an empty column. Items of the system's
/// bottom bar, which it stands at the foot of the column; Find Note and New Note stay longest when the column is short.
struct PhoneSideBar: ToolbarContent {
    /// False while the keyboard is up, which the column's room is left to.
    let isShown: Bool
    let tabCount: Int
    let accent: Color
    let actions: PhoneBottomBarActions

    var body: some ToolbarContent {
        if isShown {
            if let showLinks = actions.showLinks {
                ToolbarItem(placement: .bottomBar) {
                    Button("Links and Outline", systemImage: "link", action: showLinks)
                        .tint(.primary)
                        .explained(.linksAndOutline, showsOnLongPress: false)
                        .accessibilityIdentifier("phoneBottomBarLinks")
                }
            }
            ToolbarItem(placement: .bottomBar) {
                Button("Find Note", systemImage: "magnifyingglass", action: actions.find)
                    .tint(.primary)
                    .explained(.findNote, showsOnLongPress: false)
                    .accessibilityIdentifier("phoneBottomBarFind")
            }
            .keptInViewWhenNarrow()
            // With one tab there is nothing to show beside it.
            if tabCount > 1 {
                ToolbarItem(placement: .bottomBar) {
                    Button(action: actions.showTabs) { TabCountLabel(count: tabCount) }
                        .tint(.primary)
                        .accessibilityLabel("Show All Tabs")
                        .accessibilityValue("\(tabCount) open")
                        .explained(.allTabs, showsOnLongPress: false)
                        .accessibilityIdentifier("phoneBottomBarTabs")
                }
            }
            ToolbarItem(placement: .bottomBar) {
                Button("New Note", systemImage: "square.and.pencil", action: actions.newNote)
                    .buttonStyle(.glassProminent)
                    .tint(accent)
                    .explained(.newNote, showsOnLongPress: false)
                    .accessibilityIdentifier("phoneBottomBarNewNote")
            }
            .keptInViewWhenNarrow()
        }
    }
}
#endif
