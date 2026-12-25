/**
 * File: CommunityPluginHostDescriptions.swift
 * -------------------------------------------
 * Layer: UI
 * Description: What community plugins are told of the core plugins, and what a person is told of a plugin that cannot run.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

/// A core plugin as community plugins look it up (`app.internalPlugins`), with the settings Graphite shares with Obsidian.
struct CorePluginDescription: Equatable {
    /// Obsidian's name for it.
    let identifier: String
    let isEnabled: Bool
    var options: [String: String] = [:]

    var message: [String: Any] { ["identifier": identifier, "isEnabled": isEnabled, "options": options] }
}

extension WorkspaceModel {
    var corePluginDescriptions: [CorePluginDescription] {
        [
            CorePluginDescription(identifier: "daily-notes", isEnabled: preferences.isEnabled(.dailyNotes),
                                  options: ["format": dailyNoteSettings.format, "folder": dailyNoteSettings.folder, "template": dailyNoteSettings.template]),
            CorePluginDescription(identifier: "templates", isEnabled: preferences.isEnabled(.templates),
                                  options: ["folder": templateSettings.folder, "dateFormat": templateSettings.dateFormat,
                                            "timeFormat": templateSettings.timeFormat]),
            CorePluginDescription(identifier: "bookmarks", isEnabled: preferences.isEnabled(.bookmarks)),
            CorePluginDescription(identifier: "graph", isEnabled: preferences.isEnabled(.graph)),
            CorePluginDescription(identifier: "canvas", isEnabled: preferences.isEnabled(.canvas)),
            CorePluginDescription(identifier: "bases", isEnabled: preferences.isEnabled(.bases)),
            CorePluginDescription(identifier: "file-recovery", isEnabled: preferences.isEnabled(.fileRecovery)),
            CorePluginDescription(identifier: "page-preview", isEnabled: preferences.isEnabled(.pagePreview)),
        ]
    }
}

extension CommunityPluginHost {
    /// The daily notes' or templates' settings, or a core plugin's switch, changed in `window`, there or in Obsidian. Told only
    /// as they started, a calendar plugin went on making the day's note in the folder and with the name of before.
    func corePluginsDidChange(in window: WorkspaceModel) {
        guard isRuntimeRunning, window === workspace else { return }
        Task { await sendVaultConfiguration() }
    }

    /// Sends the vault's settings and those of the core plugins as they are now.
    func sendVaultConfiguration() async {
        let configuration = await applicationConfiguration()
        guard let workspace else { return }
        _ = try? await send(["operation": "vault.configuration", "configuration": configuration, // Plugins that stopped meanwhile hear nothing.
                             "corePlugins": workspace.corePluginDescriptions.map(\.message)])
    }

    /// Why a plugin cannot run here, in words for the person.
    static func describe(_ compatibility: CommunityPluginCompatibility) -> String {
        compatibility.blockers.map { blocker in
            switch blocker {
            case .desktopOnly: "This plugin is for Obsidian's desktop app only; it needs Node.js or Electron, which iPad and iPhone apps do not have."
            case .needsNewerApi(let required): "This plugin needs Obsidian \(required) or newer. Graphite provides the plugin API of Obsidian \(CommunityPluginCompatibility.providedApiVersion)."
            case .missingMainScript: "The plugin's folder has no main.js."
            }
        }.joined(separator: " ")
    }
}
