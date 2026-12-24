/**
 * File: LibraryViewOptions.swift
 * ------------------------------
 * Layer: UI
 * Description: What the library's View Options menu holds: choosing tiles, which files the grid shows and in which order, and
 *              the vaults.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import GraphiteCore
import SwiftUI

/// The menu's items, for the library's own row and for the window's bar where that holds the library's controls.
struct LibraryViewOptions: View {
    @Bindable var library: LibraryModel
    let sortOrder: FileSortOrder
    let setSortOrder: (FileSortOrder) -> Void
    let select: () -> Void
    /// Nil where a sidebar holds the vaults, or a window has none to offer.
    let showVaults: (() -> Void)?

    var body: some View {
        Button("Select", systemImage: "checkmark.circle", action: select)
            .disabled(library.items.isEmpty)
        Divider()
        Picker("Show", selection: $library.filter) {
            ForEach(LibraryFilter.allCases) { filter in Label(filter.title, systemImage: filter.systemImage).tag(filter) }
        }
        Picker("Sort By", selection: Binding(get: { sortOrder }, set: setSortOrder)) {
            ForEach(FileSortOrder.allCases) { sortOrder in Text(sortOrder.title).tag(sortOrder) }
        }
        .pickerStyle(.menu)
        if let showVaults {
            Divider()
            Button("Vaults…", systemImage: "books.vertical", action: showVaults)
        }
    }
}
