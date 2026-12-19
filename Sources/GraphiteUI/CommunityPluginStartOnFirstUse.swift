/**
 * File: CommunityPluginStartOnFirstUse.swift
 * ------------------------------------------
 * Layer: UI
 * Description: Starts a vault's community plugins at their first use rather than with the vault when every
 *              enabled plugin only draws, by what each plugin was seen doing in earlier runs.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 19/12/2026
 */

import CryptoKit
import Foundation
import GraphiteCore

/// What Graphite remembers on the device of each plugin of a vault from the runs it was loaded in: what it was
/// seen doing (`plugin.activity`) and what it offered (code block languages, commands, ribbon buttons). A vault
/// whose enabled plugins all just draw opens without starting them; what they offered stands in for them until
/// a note shows one of their blocks, a command or ribbon button of theirs runs, or their options open.
struct CommunityPluginStartRecord: Codable, Equatable {
    struct RecordedHotkey: Codable, Equatable {
        let modifiers: [String]
        let key: String
    }

    struct RecordedCommand: Codable, Equatable {
        let id: String
        let name: String
        let needsEditor: Bool
        let hotkeys: [RecordedHotkey]
    }

    struct Plugin: Codable, Equatable {
        /// The plugin's version, its `main.js` size and date, and a digest of its settings (`data.json`) as it loaded
        /// them: other code or other settings are a plugin not seen yet, which starts with the vault and is learnt again.
        var fingerprint: String
        /// Everything the plugin was seen doing in a run of this code, kept across launches.
        var activities: Set<String> = []
        var codeBlockLanguages: [String] = []
        /// Whether it changes how notes read (`registerMarkdownPostProcessor`), so any note in the reading view needs it.
        var drawsSections = false
        var basesViewTypes: [String] = []
        var commands: [RecordedCommand] = []
        var ribbonTitles: [String] = []
        var hasSettingTab = false
    }

    var plugins: [String: Plugin] = [:]

    /// Workspace events that follow the person (the note opened, typing, menus): a plugin listening to one
    /// acts while the person works, so it starts with the vault.
    static let personEventNames: Set<String> = [
        "file-open", "active-leaf-change", "editor-change", "editor-paste", "editor-drop", "editor-menu", "file-menu", "files-menu",
        "url-menu", "link-menu", "hover-link", "quick-preview", "quit",
    ]

    /// The notifications that change what plugins offer, which the record keeps.
    static let changingNotifications: Set<String> = [
        "commands.changed", "ribbon.changed", "codeBlocks.changed", "postProcessors.changed", "basesViews.changed", "plugin.settingTabChanged",
    ]

    /// Whether a plugin seen doing `activities` can wait for its first use: it never changed a file outside its
    /// own folder, never suggested as the person types, showed no file type in a view of its own, and listened to
    /// no event that follows the person. Listening to the vault or the metadata cache alone keeps its own index,
    /// which it builds from the whole vault when it starts.
    static func waitsForFirstUse(_ activities: Set<String>) -> Bool {
        activities.allSatisfy { activity in
            if activity == "writes" || activity == "suggests" || activity == "showsFiles" { return false }
            if activity.hasPrefix("listens:workspace:") { return !personEventNames.contains(String(activity.dropFirst("listens:workspace:".count))) }
            return true
        }
    }

    /// Whether a note's text uses a waiting plugin: a fenced code block of one of `languages`, or inline code that starts
    /// with one of `inlineQueryPrefixes` (Dataview's inline queries, `= …` and `$= …`). Opening such a note starts the
    /// plugins before the note is drawn; a false match only starts them a little early.
    static func noteUsesWaitingPlugins(_ text: String, languages: Set<String>, inlineQueryPrefixes: [String]) -> Bool {
        if inlineQueryPrefixes.contains(where: { prefix in text.contains("`" + prefix) }) { return true }
        guard !languages.isEmpty, text.contains("```") || text.contains("~~~") else { return false }
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.drop { character in character == " " || character == "\t" || character == ">" }
            guard trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") else { continue }
            let language = trimmed.drop { character in character == "`" || character == "~" }.prefix { character in !character.isWhitespace && character != "{" }
            if languages.contains(String(language).lowercased()) { return true }
        }
        return false
    }

    /// Dataview's inline query prefixes from its settings (`data.json`), its defaults when it has none.
    static func dataviewInlineQueryPrefixes(settings: Data?) -> [String] {
        struct InlineQuerySettings: Decodable {
            let inlineQueryPrefix: String?
            let inlineJsQueryPrefix: String?
        }
        let values = settings.flatMap { data in try? JSONDecoder().decode(InlineQuerySettings.self, from: data) } // unreadable: the defaults
        return [values?.inlineQueryPrefix ?? "=", values?.inlineJsQueryPrefix ?? "$="].filter { prefix in !prefix.isEmpty }
    }

    /// The fingerprint of a plugin's code and settings: its version, its `main.js` size and modification time, and a
    /// digest of its `data.json` (`settings`, nil without one). Settings saved again unchanged, as Omnisearch saves
    /// its own at each start, keep the fingerprint; settings changed by the person or another device change it.
    static func fingerprint(version: String, mainScriptAttributes attributes: [FileAttributeKey: Any]?, settings: Data?) -> String? {
        guard let attributes, let size = attributes[.size] as? NSNumber, let modified = attributes[.modificationDate] as? Date else { return nil }
        let settingsDigest = settings.map { data in SHA256.hash(data: data).map { byte in String(format: "%02x", byte) }.joined() } ?? "none"
        return version + "|" + size.stringValue + "|" + String(Int64(modified.timeIntervalSince1970 * 1000)) + "|settings:" + settingsDigest
    }
}

/// What the host learns while its plugins run, and the start and save under way, for `CommunityPluginStartRecord`.
struct CommunityPluginStartLearning {
    /// Each plugin started in this run, by the fingerprint of the code it ran, and what it was seen doing.
    var fingerprints: [String: String] = [:]
    var activities: [String: Set<String>] = [:]
    /// The base view types the waiting plugins offered, whose bases start them.
    var offeredBasesViewTypes: Set<String> = []
    /// The inline query prefixes of a waiting Dataview, whose notes start it when they open.
    var inlineQueryPrefixes: [String] = []
    var firstUseStart: Task<Void, Never>?
}

extension CommunityPluginHost {
    private static func startRecordKey(for vaultIdentifier: UUID) -> String { "GraphiteCommunityPluginStartRecord." + vaultIdentifier.uuidString }

    static func forgetStartRecord(of vaultIdentifier: UUID, defaults: UserDefaults) {
        defaults.removeObject(forKey: startRecordKey(for: vaultIdentifier))
    }

    func startRecord(for vaultIdentifier: UUID) -> CommunityPluginStartRecord {
        guard let data = recordDefaults.data(forKey: Self.startRecordKey(for: vaultIdentifier)) else { return CommunityPluginStartRecord() }
        let decoder = JSONDecoder()
        return (try? decoder.decode(CommunityPluginStartRecord.self, from: data)) ?? CommunityPluginStartRecord() // unreadable: learnt again
    }

    /// The fingerprints of `plugins`' code and settings, read off the main thread; a plugin whose `main.js` cannot be read has none.
    static func fingerprints(of plugins: [InstalledCommunityPlugin], root: URL) async -> [String: String] {
        await Task.detached(priority: .userInitiated) {
            var fingerprints: [String: String] = [:]
            for plugin in plugins {
                let folder = root.appendingPathComponent(plugin.folder.rawValue)
                let script = folder.appendingPathComponent("main.js").path
                let attributes = try? FileManager.default.attributesOfItem(atPath: script) // unreadable: the plugin starts with the vault
                let settings = try? Data(contentsOf: folder.appendingPathComponent("data.json")) // none: the plugin's defaults
                fingerprints[plugin.id] = CommunityPluginStartRecord.fingerprint(version: plugin.manifest.version, mainScriptAttributes: attributes,
                                                                                 settings: settings)
            }
            return fingerprints
        }.value
    }

    /// What the enabled plugins offered when they last ran, when every one of them can wait for its first use;
    /// nil when any is new, changed, or does more than draw, or when the vault's layout holds a plugin view to show.
    func recordedContributionsIfEveryPluginWaits() async -> [String: CommunityPluginStartRecord.Plugin]? {
        guard let workspace, let vaultIdentifier, let root = workspace.folderAccess?.root, !workspace.hasPluginViewsToRestore else { return nil }
        let plugins = pluginsEnabledToRun
        guard !plugins.isEmpty else { return nil }
        let record = startRecord(for: vaultIdentifier)
        let fingerprints = await Self.fingerprints(of: plugins, root: root)
        var recorded: [String: CommunityPluginStartRecord.Plugin] = [:]
        for plugin in plugins {
            guard let entry = record.plugins[plugin.id], let fingerprint = fingerprints[plugin.id], entry.fingerprint == fingerprint,
                  CommunityPluginStartRecord.waitsForFirstUse(entry.activities) else { return nil }
            recorded[plugin.id] = entry
        }
        if recorded["dataview"]?.drawsSections == true {
            let settings = root.appendingPathComponent(".obsidian/plugins/dataview/data.json")
            startLearning.inlineQueryPrefixes = await Task.detached {
                CommunityPluginStartRecord.dataviewInlineQueryPrefixes(settings: try? Data(contentsOf: settings)) // none: its defaults
            }.value
        }
        return recorded
    }

    /// Starts the plugins that wait for their first use, once, and returns when they have loaded; at once when none wait.
    /// The start itself never calls this (restoring views sends `view.restore`), so it never waits for itself.
    func startForFirstUse() async {
        if isWaitingForFirstUse, startLearning.firstUseStart == nil {
            leaveWaitingForFirstUse(keepingRecordedContributions: true)
            startLearning.firstUseStart = Task { await startWaitingPlugins() }
        }
        await startLearning.firstUseStart?.value
    }

    /// The focused note changed while the plugins wait: a note with one of their blocks or an inline query starts them
    /// as it opens, in any view, rather than when it is first drawn.
    func startForFirstUseIfTheActiveNoteUsesThem() {
        guard isWaitingForFirstUse, let text = workspace?.markdownSession?.text,
              CommunityPluginStartRecord.noteUsesWaitingPlugins(text, languages: codeBlockLanguages, inlineQueryPrefixes: startLearning.inlineQueryPrefixes)
        else { return }
        startForFirstUseSoon()
    }

    /// Asks for the first-use start from a place that cannot wait for it (a view deciding what it shows).
    func startForFirstUseSoon() {
        guard isWaitingForFirstUse else { return }
        Task { await startForFirstUse() }
    }

    // MARK: Learning

    func pluginDid(_ activity: String, pluginIdentifier: String) {
        guard startLearning.activities[pluginIdentifier]?.contains(activity) != true else { return }
        startLearning.activities[pluginIdentifier, default: []].insert(activity)
        startRecordDidChange()
    }

    /// Saves the record from what the running plugins offer now. Nothing is saved while they load: the start saves
    /// once at its end, when it knows the code each plugin ran; later changes (a plugin enabled, an activity seen) are rare.
    func startRecordDidChange() {
        guard runtimePhase == .running, !startLearning.fingerprints.isEmpty else { return }
        saveStartRecord()
    }

    func saveStartRecord() {
        guard let vaultIdentifier, runtimePhase == .running else { return }
        var record = startRecord(for: vaultIdentifier)
        for (pluginIdentifier, fingerprint) in startLearning.fingerprints where loadStates[pluginIdentifier] == .loaded {
            var entry = record.plugins[pluginIdentifier].flatMap { entry in entry.fingerprint == fingerprint ? entry : nil }
                ?? CommunityPluginStartRecord.Plugin(fingerprint: fingerprint)
            entry.activities.formUnion(startLearning.activities[pluginIdentifier] ?? [])
            entry.codeBlockLanguages = codeBlockLanguageOwners.filter { _, owner in owner == pluginIdentifier }.keys.sorted()
            entry.drawsSections = postProcessingPluginIdentifiers.contains(pluginIdentifier)
            entry.basesViewTypes = pluginBasesViews.values.filter { registration in registration.pluginIdentifier == pluginIdentifier }.map(\.viewType).sorted()
            entry.commands = commands.filter { command in command.pluginIdentifier == pluginIdentifier }.map { command in
                let hotkeys = command.defaultCombinations.map { combination in
                    CommunityPluginStartRecord.RecordedHotkey(modifiers: combination.obsidianModifierNames, key: combination.key.obsidianName)
                }
                return CommunityPluginStartRecord.RecordedCommand(id: command.id, name: command.name, needsEditor: command.needsEditor, hotkeys: hotkeys)
            }
            entry.ribbonTitles = ribbonActions.filter { action in action.pluginIdentifier == pluginIdentifier }.map(\.title)
            entry.hasSettingTab = pluginsWithSettings.contains(pluginIdentifier)
            record.plugins[pluginIdentifier] = entry
        }
        // Plugins no longer installed are forgotten.
        let installed = Set(inventory.plugins.map(\.id))
        record.plugins = record.plugins.filter { pluginIdentifier, _ in installed.contains(pluginIdentifier) }
        guard let data = try? JSONEncoder().encode(record) else { return } // not kept: the plugins start with the vault
        recordDefaults.set(data, forKey: Self.startRecordKey(for: vaultIdentifier))
    }

    // MARK: Standing in for the plugins

    /// The recorded code block languages, by the plugin that draws them; the first plugin by name keeps a shared one.
    static func codeBlockLanguageOwners(from recorded: [String: CommunityPluginStartRecord.Plugin]) -> [String: String] {
        var owners: [String: String] = [:]
        for pluginIdentifier in recorded.keys.sorted() {
            for language in recorded[pluginIdentifier]?.codeBlockLanguages ?? [] where owners[language] == nil { owners[language] = pluginIdentifier }
        }
        return owners
    }

    static func commands(from recorded: [String: CommunityPluginStartRecord.Plugin]) -> [CommunityPluginCommand] {
        recorded.keys.sorted().flatMap { pluginIdentifier in
            (recorded[pluginIdentifier]?.commands ?? []).map { command in
                let combinations = command.hotkeys.compactMap { hotkey in KeyCombination(obsidianModifiers: hotkey.modifiers, key: hotkey.key) }
                return CommunityPluginCommand(id: command.id, name: command.name, needsEditor: command.needsEditor, pluginIdentifier: pluginIdentifier,
                                              defaultCombinations: combinations)
            }
        }
    }

    /// The ribbon buttons recorded, named `first-use:<plugin>:<position>` until the plugin's own arrive.
    static func ribbonActions(from recorded: [String: CommunityPluginStartRecord.Plugin]) -> [CommunityPluginRibbonAction] {
        recorded.keys.sorted().flatMap { pluginIdentifier in
            (recorded[pluginIdentifier]?.ribbonTitles ?? []).enumerated().map { position, title in
                CommunityPluginRibbonAction(id: firstUseRibbonPrefix + pluginIdentifier + ":" + String(position), pluginIdentifier: pluginIdentifier,
                                            title: title)
            }
        }
    }

    static let firstUseRibbonPrefix = "first-use:"

    /// The plugin's own ribbon button for one recorded before it started, by plugin and title.
    func runningRibbonAction(for ribbonAction: CommunityPluginRibbonAction) -> CommunityPluginRibbonAction? {
        guard ribbonAction.id.hasPrefix(Self.firstUseRibbonPrefix) else { return ribbonAction }
        return ribbonActions.first { action in
            !action.id.hasPrefix(Self.firstUseRibbonPrefix) && action.pluginIdentifier == ribbonAction.pluginIdentifier && action.title == ribbonAction.title
        }
    }

    /// Whether a base view of `viewType` is one a plugin waiting for its first use offered.
    func waitingPluginOffersBasesView(_ viewType: String) -> Bool {
        isWaitingForFirstUse && startLearning.offeredBasesViewTypes.contains(viewType)
    }
}

extension WorkspaceModel {
    /// Whether the layout restored for this vault holds plugin views, which their plugins show when they start.
    var hasPluginViewsToRestore: Bool {
        tabDocuments.values.contains { document in document.restorablePluginView != nil } || !restorableSidebarPluginViews.views.isEmpty
    }
}
