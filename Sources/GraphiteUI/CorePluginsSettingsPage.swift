/**
 * File: CorePluginsSettingsPage.swift
 * -----------------------------------
 * Layer: UI
 * Description: Settings › Core Plugins: a switch for each of Graphite's features that can be turned off, in one list on
 *              the iPad and the Mac and grouped by what they do on a phone, and the offer to delete Read Aloud's voices
 *              when it is turned off.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.4
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteVoices

/// Settings › Core Plugins.
struct CorePluginsSettingsPage: View {
    @Bindable var workspace: WorkspaceModel
    @Bindable var preferences: GraphitePreferences
    @State private var offersVoiceDeletion = false
    @State private var downloadedVoiceBytes: Int64 = 0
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
        Toggle(isOn: Binding(get: { preferences.isEnabled(plugin) }, set: { isEnabled in setEnabled(plugin, isEnabled) })) {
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
        .confirmationDialog("Delete Downloaded Voices?", isPresented: voiceDeletionOffer(for: plugin), titleVisibility: .visible) {
            Button("Delete Voices and Prepared Audio", role: .destructive) {
                Task { await ReadAloudVoices.library?.deleteEverything() }
            }
            Button("Keep Them", role: .cancel) {}
        } message: {
            Text("Read Aloud is off. Its voices and prepared audio take \(NeuralVoicesSection.size(downloadedVoiceBytes)). "
                + "Keep them to turn Read Aloud back on without downloading again.")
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

    /// Anchored to Read Aloud's own switch, so on iPad the question points at what was turned off.
    private func voiceDeletionOffer(for plugin: CorePlugin) -> Binding<Bool> {
        plugin == .readAloud ? $offersVoiceDeletion : .constant(false)
    }

    /// Turning Read Aloud off stops any reading (`WorkspaceModel.setCorePluginEnabled`) and
    /// offers to free the space its voices take; nothing is deleted without that answer.
    private func setEnabled(_ plugin: CorePlugin, _ isEnabled: Bool) {
        workspace.setCorePluginEnabled(plugin, isEnabled)
        guard plugin == .readAloud, !isEnabled else { return }
        guard let library = ReadAloudVoices.library else { return }
        Task {
            await library.refreshCacheSize()
            downloadedVoiceBytes = library.voiceBytesOnDisk + library.cacheBytes
            if downloadedVoiceBytes > 0 { offersVoiceDeletion = true }
        }
    }
}
