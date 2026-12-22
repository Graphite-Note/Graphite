/**
 * File: GraphiteCommandsGoMenu.swift
 * ----------------------------------
 * Layer: UI
 * Description: The menu bar's Go menu: back and forward, the tabs, the daily notes and the other side of a split.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

extension WorkspaceModel {
    /// Whether Go's items take the window to another tab or file: not behind a sheet or an alert, which is about what it
    /// opened over.
    func offersOtherPlaces(window: WindowActions?) -> Bool { window?.cover?.hasSheet != true }
}

extension GraphiteCommands {
    @ViewBuilder var goCommands: some View {
        Button("Back") { actOnTabs { workspace in Task { await workspace.goBack() } } }
            .keyboardShortcut(shortcut(.goBack))
            .disabled(workspace?.history.canGoBack != true)
        Button("Forward") { actOnTabs { workspace in Task { await workspace.goForward() } } }
            .keyboardShortcut(shortcut(.goForward))
            .disabled(workspace?.history.canGoForward != true)
        Divider()
        Button("Next Tab") { actOnTabs { workspace in workspace.activateNeighborTab(forward: true) } }
            .keyboardShortcut(shortcut(.nextTab))
            .disabled((workspace?.layout.focusedGroup.tabs.count ?? 0) < 2)
        Button("Previous Tab") { actOnTabs { workspace in workspace.activateNeighborTab(forward: false) } }
            .keyboardShortcut(shortcut(.previousTab))
            .disabled((workspace?.layout.focusedGroup.tabs.count ?? 0) < 2)
        Menu("Go to Tab") {
            ForEach(1...8, id: \.self) { number in
                Button("Tab \(number)") { actOnTabs { workspace in workspace.activateTab(atPosition: number - 1) } }
                    .keyboardShortcut(GraphiteCommand.goToTab(number).flatMap(shortcut))
            }
            Button("Last Tab") { actOnTabs { workspace in workspace.activateTab(atPosition: Int.max) } }
                .keyboardShortcut(shortcut(.goToLastTab))
        }
        .disabled(workspace == nil)
        if offers(.dailyNotes) {
            Divider()
            dailyNoteItems.disabled(workspace == nil)
            Divider()
        }
        Button("Focus the Other Side") {
            actOnTabs { workspace in
                guard let other = workspace.layout.otherGroup(than: workspace.layout.focusedGroupID) else { return }
                workspace.focusGroup(other.id)
            }
        }
        .keyboardShortcut(shortcut(.focusOtherSide))
        .disabled(workspace?.layout.isSplit != true)
    }

    @ViewBuilder private var dailyNoteItems: some View {
        Button("Today's Daily Note") { actOnTabs { workspace in Task { await workspace.openDailyNote() } } }
            .keyboardShortcut(shortcut(.todaysDailyNote))
        Button("Previous Daily Note") { actOnTabs { workspace in Task { await workspace.openAdjacentDailyNote(forward: false) } } }
            .keyboardShortcut(shortcut(.previousDailyNote))
        Button("Next Daily Note") { actOnTabs { workspace in Task { await workspace.openAdjacentDailyNote(forward: true) } } }
            .keyboardShortcut(shortcut(.nextDailyNote))
    }
}
