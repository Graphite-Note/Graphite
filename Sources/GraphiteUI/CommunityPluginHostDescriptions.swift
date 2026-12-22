/**
 * File: CommunityPluginHostDescriptions.swift
 * -------------------------------------------
 * Layer: UI
 * Description: What community plugins are told of the core plugins, and what a person is told of a plugin that cannot run.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

extension CommunityPluginHost {
    /// Obsidian's core plugins that community plugins look up (`app.internalPlugins`), with
    /// the settings Graphite shares with Obsidian.
    func corePluginDescriptions(_ workspace: WorkspaceModel) -> [[String: Any]] {
        let dailyNotes = workspace.dailyNoteSettings
        let templates = workspace.templateSettings
        return [
            ["identifier": "daily-notes", "isEnabled": workspace.preferences.isEnabled(.dailyNotes),
             "options": ["format": dailyNotes.format, "folder": dailyNotes.folder, "template": dailyNotes.template]],
            ["identifier": "templates", "isEnabled": workspace.preferences.isEnabled(.templates),
             "options": ["folder": templates.folder, "dateFormat": templates.dateFormat, "timeFormat": templates.timeFormat]],
            ["identifier": "bookmarks", "isEnabled": workspace.preferences.isEnabled(.bookmarks), "options": [:] as [String: Any]],
            ["identifier": "graph", "isEnabled": workspace.preferences.isEnabled(.graph), "options": [:] as [String: Any]],
            ["identifier": "canvas", "isEnabled": workspace.preferences.isEnabled(.canvas), "options": [:] as [String: Any]],
            ["identifier": "bases", "isEnabled": workspace.preferences.isEnabled(.bases), "options": [:] as [String: Any]],
            ["identifier": "file-recovery", "isEnabled": workspace.preferences.isEnabled(.fileRecovery), "options": [:] as [String: Any]],
            ["identifier": "page-preview", "isEnabled": workspace.preferences.isEnabled(.pagePreview), "options": [String: String]()],
        ]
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
