/**
 * File: SidebarSearchResultsField.swift
 * -------------------------------------
 * Layer: UI
 * Description: The query's field over the sidebar's search results on the Mac. The Mac's search field is in the window's
 *              toolbar, where AppKit puts it, and its results replace the file tree in the sidebar, far from it: while a
 *              search shows, the same query stands as a field at the top of the results, in the place of the file tree's
 *              Filter field, so typing, editing and clearing it happen beside the results. Both fields are one query.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import SwiftUI

/// Where the sidebar's search shows its query: the Mac, while a search has results to show, and no panel or picker has
/// taken the sidebar's list over. The toolbar's field keeps the keyboard and the operator suggestions it offers.
enum SidebarSearchResultsFieldPlace {
    static func isShown(isMac: Bool, hasVault: Bool, query: String) -> Bool {
        isMac && hasVault && !query.isEmpty
    }
}

extension VaultSidebar {
    /// The Mac's search results show the query's field above them (`SidebarSearchResultsField`).
    var showsSearchFieldOverResults: Bool {
        SidebarSearchResultsFieldPlace.isShown(isMac: SettingsDevice.current == .mac, hasVault: workspace.store != nil, query: workspace.sidebarSearch.query)
    }
}

struct SidebarSearchResultsField: View {
    @Binding var query: String
    /// Whether a search shows (`VaultSidebar.showsSearchFieldOverResults`), which is only on the Mac, under its row of panel icons.
    let isShown: Bool
    @FocusState private var isFocused: Bool

    var body: some View {
        // Emptied to type another search, the field stays until it is left: it went with its last letter, and the next
        // ones were typed nowhere.
        if isShown || isFocused { field }
    }

    private var field: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search Notes", text: $query)
                .focused($isFocused)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(macOS)
                // The Mac's field editor takes Escape as Cancel before a key press reaches the field.
                .onExitCommand {
                    query = ""
                    isFocused = false
                }
                #endif
                .accessibilityLabel("Search Notes")
            Button("Clear Search", systemImage: "xmark.circle.fill") { query = "" }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Clear Search")
        }
        .interfaceFont(.body)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, SidebarNavigatorBarLayout.horizontalInset).padding(.bottom, 6)
    }
}
