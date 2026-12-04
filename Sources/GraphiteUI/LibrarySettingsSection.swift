/**
 * File: LibrarySettingsSection.swift
 * ----------------------------------
 * Layer: UI
 * Description: Settings > Appearance: how files are shown, as a library or as a list.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 04/12/2026
 */

import SwiftUI

/// Library or List, in Settings › Appearance, the one place to choose (2026-12-04: the switch left the sidebar's and the
/// library's top rows).
struct LibrarySettingsSection: View {
    @Bindable var preferences: NotebookLibraryPreferences

    /// What the section says.
    static let explanation = "Library shows folders and files as pictures of their pages; List shows Obsidian's file tree."

    var body: some View {
        Section {
            Picker("Show Files As", selection: $preferences.presentation) {
                ForEach(LibraryPresentation.allCases) { presentation in Label(presentation.title, systemImage: presentation.systemImage).tag(presentation) }
            }
        } header: {
            Text("Files")
        } footer: {
            Text(Self.explanation)
                .formFooterAlignment()
        }
    }
}

/// The top of Settings › Appearance: the app's icon, where a phone or an iPad offers a
/// choice of icons, then how files are shown.
struct AppIconAndFilesSections: View {
    let library: NotebookLibraryPreferences

    var body: some View {
        #if os(iOS)
        AppIconSettingsSection()
        #endif
        LibrarySettingsSection(preferences: library)
    }
}
