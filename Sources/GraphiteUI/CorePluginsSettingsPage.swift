/**
 * File: CorePluginsSettingsPage.swift
 * -----------------------------------
 * Layer: UI
 * Description: Settings › Core Plugins: a switch for each of Graphite's features that can be turned off, in one list on
 *              the iPad and the Mac and grouped by what they do on a phone.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.5
 * Date: 22/12/2026
 */

import SwiftUI

/// Settings › Core Plugins.
struct CorePluginsSettingsPage: View {
    @Bindable var workspace: WorkspaceModel
    @Bindable var preferences: GraphitePreferences
    @State private var usesLaTeXSuiteInObsidian = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isPhone: Bool { SettingsDevice.current == .phone }

    var body: some View {
        Form {
            if isPhone {
                ForEach(CorePluginGroup.allCases) { group in
                    Section(group.title) { ForEach(group.plugins) { plugin in pluginSwitch(plugin) } }
                }
                Section {} footer: { footer }
            } else {
                Section {
                    ForEach(CorePlugin.allCases) { plugin in pluginSwitch(plugin) }
                } footer: { footer }
            }
        }
        .navigationTitle(SettingsDevice.current.corePluginsName)
        .task(id: workspace.currentVaultIdentifier) { usesLaTeXSuiteInObsidian = await workspace.mathSnippets.usesLaTeXSuiteInObsidian() }
    }

    private var footer: some View {
        Text(SettingsDevice.current.text(
            onPhone: "Turning a plugin off hides it. It never changes your notes. These switches are kept on this phone, for every vault.",
            elsewhere: "Turning a plugin off hides it in Graphite. It never changes your notes. These switches are kept on this device, for every vault; "
                + "Obsidian's own list of core plugins is not read, since the two apps have different plugins."))
            .formFooterAlignment()
    }

    private func pluginSwitch(_ plugin: CorePlugin) -> some View {
        Toggle(isOn: Binding(get: { preferences.isEnabled(plugin) }, set: { isEnabled in workspace.setCorePluginEnabled(plugin, isEnabled) })) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isPhone ? plugin.phoneTitle : plugin.title)
                    Text(isPhone ? plugin.phoneSummary : plugin.summary(hasRightSidebar: horizontalSizeClass != .compact))
                        .font(.caption).foregroundStyle(.secondary)
                    if plugin == .mathSnippets, usesLaTeXSuiteInObsidian, !preferences.isEnabled(plugin) {
                        Text("Obsidian uses LaTeX Suite in this vault. Turn this on to type with the same snippets here.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } icon: { pluginIcon(plugin) }
            // A phone at the accessibility text sizes drops the icon, as Settings' list does: beside it "Properties" and
            // "Templates" broke in the middle and the summary started under the icon (checked 2026-12-02).
            .labelStyle(SettingsRowLabelStyle(showsIcon: !(isPhone && dynamicTypeSize.isAccessibilitySize)))
        }
    }

    /// The Mac's form gives each icon its own width, so the titles beside them did not line up (seen 2026-12-22); there every
    /// icon takes the width of the widest, Word Count's. The lists of the iPad and the iPhone line them up themselves.
    private func pluginIcon(_ plugin: CorePlugin) -> some View {
        let icon = Image(systemName: plugin.systemImage)
        #if os(macOS)
        return icon.frame(width: 22)
        #else
        return icon
        #endif
    }
}
