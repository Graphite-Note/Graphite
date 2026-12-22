/**
 * File: CommunityPluginContributions.swift
 * ----------------------------------------
 * Layer: UI
 * Description: What community plugins offer the interface (commands, ribbon buttons, code blocks, sections, options),
 *              with what plugins not loaded yet offered when they last ran standing in for their own.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
import GraphiteCore

/// What plugins offer the interface. The runtime sends each list whole, for the plugins it has loaded; the host shows
/// those lists together with what the plugins that wait for their first use, or are starting, offered when they last ran.
struct CommunityPluginContributions: Equatable {
    var commands: [CommunityPluginCommand] = []
    var ribbonActions: [CommunityPluginRibbonAction] = []
    /// The plugin that draws each code block language.
    var codeBlockLanguageOwners: [String: String] = [:]
    /// Plugins that change how notes read (`registerMarkdownPostProcessor`).
    var postProcessingPluginIdentifiers: [String] = []
    var pluginsWithSettings: Set<String> = []

    /// These, and what each plugin of `recorded` offered when it last ran, by plugin name. What a loaded plugin offers
    /// comes before anything recorded: a starting plugin's own command, button or language replaces the recorded one.
    func adding(_ recorded: [String: CommunityPluginStartRecord.Plugin]) -> CommunityPluginContributions {
        guard !recorded.isEmpty else { return self }
        var contributions = self
        let ownCommands = Set(commands.map(\.id))
        for pluginIdentifier in recorded.keys.sorted() {
            guard let entry = recorded[pluginIdentifier] else { continue }
            contributions.commands += Self.commands(of: pluginIdentifier, recordedAs: entry).filter { command in !ownCommands.contains(command.id) }
            let ownTitles = Set(ribbonActions.filter { action in action.pluginIdentifier == pluginIdentifier }.map(\.title))
            contributions.ribbonActions += Self.ribbonActions(of: pluginIdentifier, recordedAs: entry).filter { action in !ownTitles.contains(action.title) }
            for language in entry.codeBlockLanguages where contributions.codeBlockLanguageOwners[language] == nil {
                contributions.codeBlockLanguageOwners[language] = pluginIdentifier
            }
            if entry.drawsSections, !contributions.postProcessingPluginIdentifiers.contains(pluginIdentifier) {
                contributions.postProcessingPluginIdentifiers.append(pluginIdentifier)
            }
            if entry.hasSettingTab { contributions.pluginsWithSettings.insert(pluginIdentifier) }
        }
        return contributions
    }

    /// `entry` with what the loaded plugin offers now, to be recorded.
    func recording(_ pluginIdentifier: String, in entry: CommunityPluginStartRecord.Plugin) -> CommunityPluginStartRecord.Plugin {
        var recorded = entry
        recorded.codeBlockLanguages = codeBlockLanguageOwners.filter { _, owner in owner == pluginIdentifier }.keys.sorted()
        recorded.drawsSections = postProcessingPluginIdentifiers.contains(pluginIdentifier)
        recorded.commands = commands.filter { command in command.pluginIdentifier == pluginIdentifier }.map { command in
            let hotkeys = command.defaultCombinations.map { combination in
                CommunityPluginStartRecord.RecordedHotkey(modifiers: combination.obsidianModifierNames, key: combination.key.obsidianName)
            }
            return CommunityPluginStartRecord.RecordedCommand(id: command.id, name: command.name, needsEditor: command.needsEditor, hotkeys: hotkeys)
        }
        recorded.ribbonTitles = ribbonActions.filter { action in action.pluginIdentifier == pluginIdentifier }.map(\.title)
        recorded.hasSettingTab = pluginsWithSettings.contains(pluginIdentifier)
        return recorded
    }

    private static func commands(of pluginIdentifier: String, recordedAs entry: CommunityPluginStartRecord.Plugin) -> [CommunityPluginCommand] {
        entry.commands.map { command in
            let combinations = command.hotkeys.compactMap { hotkey in KeyCombination(obsidianModifiers: hotkey.modifiers, key: hotkey.key) }
            return CommunityPluginCommand(id: command.id, name: command.name, needsEditor: command.needsEditor, pluginIdentifier: pluginIdentifier,
                                          defaultCombinations: combinations)
        }
    }

    /// The ribbon buttons recorded, named `first-use:<plugin>:<position>` until the plugin's own arrive.
    private static func ribbonActions(of pluginIdentifier: String, recordedAs entry: CommunityPluginStartRecord.Plugin) -> [CommunityPluginRibbonAction] {
        entry.ribbonTitles.enumerated().map { position, title in
            CommunityPluginRibbonAction(id: firstUseRibbonPrefix + pluginIdentifier + ":" + String(position), pluginIdentifier: pluginIdentifier, title: title)
        }
    }

    private static let firstUseRibbonPrefix = "first-use:"

    /// The loaded plugin's own ribbon button for one recorded before it started, by plugin and title.
    func ownRibbonAction(for ribbonAction: CommunityPluginRibbonAction) -> CommunityPluginRibbonAction? {
        guard ribbonAction.id.hasPrefix(Self.firstUseRibbonPrefix) else { return ribbonAction }
        return ribbonActions.first { action in action.pluginIdentifier == ribbonAction.pluginIdentifier && action.title == ribbonAction.title }
    }
}
