/**
 * File: SidebarPanelsRowButtons.swift
 * -----------------------------------
 * Layer: UI
 * Description: The iPad's buttons in the row of the sidebar's panels, under its bar: Graph View and New.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import SwiftUI

/// Graph View and New beside the sidebar's panels on the iPad, whose sidebar's bar has room for one button on its right
/// (•••) and folded them into it, two taps away (`VaultSidebar.showsButtonsBesidePanels`).
struct SidebarPanelsRowButtons: View {
    let showsGraph: Bool
    let showGraph: @MainActor () -> Void
    let firstCreatedKind: CreationKind
    let isEnabled: (CorePlugin) -> Bool
    let newItemActions: NewItemActions

    var body: some View {
        Group {
            if showsGraph { GraphViewButton(showGraph: showGraph) }
            #if canImport(UIKit)
            NewItemButton(firstKind: firstCreatedKind, isEnabled: isEnabled, actions: newItemActions) {
                Label("New", systemImage: "square.and.pencil")
            }
            .tint(.primary)
            #endif
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
    }
}
