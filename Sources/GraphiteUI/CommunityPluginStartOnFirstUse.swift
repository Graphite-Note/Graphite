/**
 * File: CommunityPluginStartOnFirstUse.swift
 * ------------------------------------------
 * Layer: UI
 * Description: Starts each community plugin that only draws at its own first use rather than with the vault, by
 *              what each plugin was seen doing in earlier runs.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import CryptoKit
import Foundation
import GraphiteCore

/// What Graphite remembers on the device of each plugin of a vault from the runs it was loaded in: what it was
/// seen doing (`plugin.activity`) and what it offered (code block languages, commands, ribbon buttons). A plugin that
/// just draws is not started with the vault; what it offered stands in for it until a note shows one of its blocks,
/// one of its commands or ribbon buttons runs, its options open, or a running plugin asks for it.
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
    /// Whether the plugins styled the page the vault's theme is measured on (its classes or inline style), as Style
    /// Settings and theme settings plugins do. A record kept before this was noted does not decode, so its plugins start
    /// with the vault once and are learnt again.
    var stylesPage = false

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
    /// which it builds from the whole vault when it starts. One that styles the page (`styles`: Style Settings, a theme's
    /// own settings plugin) can wait only while the vault shows neither a theme nor snippets, since notes take its styles with them.
    static func waitsForFirstUse(_ activities: Set<String>, showsVaultStyles: Bool) -> Bool {
        activities.allSatisfy { activity in
            if activity == "styles" { return !showsVaultStyles }
            if activity == "writes" || activity == "suggests" || activity == "showsFiles" { return false }
            if activity.hasPrefix("listens:workspace:") { return !personEventNames.contains(String(activity.dropFirst("listens:workspace:".count))) }
            return true
        }
    }

    /// What `activities` say after `prefix`, such as the plugins used (`uses:`) or the globals set (`setsGlobal:`).
    static func details(of activities: Set<String>, after prefix: String) -> Set<String> {
        Set(activities.lazy.filter { activity in activity.hasPrefix(prefix) }.map { activity in String(activity.dropFirst(prefix.count)) })
    }

    /// `pluginIdentifiers`, the plugins those were seen using, and the ones these use in turn.
    func withPluginsTheyUse(_ pluginIdentifiers: Set<String>) -> Set<String> {
        var found = pluginIdentifiers
        var unread = Array(pluginIdentifiers)
        while let pluginIdentifier = unread.popLast() {
            guard let activities = plugins[pluginIdentifier]?.activities else { continue }
            for usedPlugin in Self.details(of: activities, after: "uses:") where found.insert(usedPlugin).inserted { unread.append(usedPlugin) }
        }
        return found
    }

    /// The plugins of `enabledPlugins` that can wait for their first use, with what they offered when they last ran: each
    /// ran before with its present code and settings (`fingerprints`) and only draws, has no view to show again
    /// (`viewTypesToRestore`), styles no notes (`showsVaultStyles`), and is used by no plugin that starts with the vault.
    func waitingPlugins(among enabledPlugins: [String], fingerprints: [String: String], viewTypesToRestore: Set<String>,
                        showsVaultStyles: Bool) -> [String: Plugin] {
        let mayWait = Set(enabledPlugins.filter { pluginIdentifier in
            guard let entry = plugins[pluginIdentifier], entry.fingerprint == fingerprints[pluginIdentifier] else { return false }
            return Self.waitsForFirstUse(entry.activities, showsVaultStyles: showsVaultStyles)
                && Self.details(of: entry.activities, after: "registersView:").isDisjoint(with: viewTypesToRestore)
        })
        let startingWithTheVault = withPluginsTheyUse(Set(enabledPlugins).subtracting(mayWait))
        return plugins.filter { pluginIdentifier, _ in mayWait.contains(pluginIdentifier) && !startingWithTheVault.contains(pluginIdentifier) }
    }

    /// The plugins a note's text uses: the owners (`languageOwners`) of its fenced code blocks' languages, and Dataview for
    /// inline code that starts with one of `inlineQueryPrefixes` (its inline queries, `= …` and `$= …`). Opening such a
    /// note starts them before it is drawn; a false match only starts one a little early.
    static func pluginsUsed(inNote text: String, languageOwners: [String: String], inlineQueryPrefixes: [String]) -> Set<String> {
        var usedPlugins: Set<String> = []
        if inlineQueryPrefixes.contains(where: { prefix in text.contains("`" + prefix) }) { usedPlugins.insert("dataview") }
        guard !languageOwners.isEmpty, text.contains("```") || text.contains("~~~") else { return usedPlugins }
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = String(line.drop { character in character == " " || character == "\t" || character == ">" })
            // A list item may start with the fence (```` - ```dataview ````), which its plugin draws as any other.
            guard let info = (MarkdownFenceSyntax.opening(trimmed) ?? MarkdownFenceSyntax.openingAfterListMarker(trimmed))?.info else { continue }
            let language = String(info.prefix { character in !character.isWhitespace && character != "{" })
            if let owner = languageOwners[language] ?? languageOwners[language.lowercased()] { usedPlugins.insert(owner) }
        }
        return usedPlugins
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
    /// its own at each start, keep the fingerprint; settings changed by the person or another device change it. It begins
    /// with the version of what is learnt, so that every plugin is learnt again when Graphite learns more of them.
    static func fingerprint(version: String, mainScriptAttributes attributes: [FileAttributeKey: Any]?, settings: Data?) -> String? {
        guard let attributes, let size = attributes[.size] as? NSNumber, let modified = attributes[.modificationDate] as? Date else { return nil }
        let settingsDigest = settings.map { data in SHA256.hash(data: data).map { byte in String(format: "%02x", byte) }.joined() } ?? "none"
        return "2|" + version + "|" + size.stringValue + "|" + String(Int64(modified.timeIntervalSince1970 * 1000)) + "|settings:" + settingsDigest
    }
}

/// What the host learns while its plugins run, for `CommunityPluginStartRecord`, and the starts under way.
struct CommunityPluginStartLearning {
    /// Each plugin started in this run, by the fingerprint of the code it ran, and what it was seen doing.
    var fingerprints: [String: String] = [:]
    /// The same for the plugins still loading, whose activities are not all known yet.
    var fingerprintsOfLoadingPlugins: [String: String] = [:]
    var activities: [String: Set<String>] = [:]
    /// The inline query prefixes of a waiting Dataview, whose notes start it when they open.
    var inlineQueryPrefixes: [String] = []
    /// What waits for each starting plugin to have loaded.
    var startWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]
}

/// A waiting plugin as the runtime hears of it, for plugins that ask for it.
struct CommunityPluginWaitingDescription: Encodable {
    /// Its `manifest.json`.
    let manifestText: String
    /// The globals it was seen setting as it loaded.
    let globalNames: [String]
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

    /// The enabled plugins that can wait for their first use, with what they offered when they last ran.
    func pluginsThatCanWait() async -> [String: CommunityPluginStartRecord.Plugin] {
        guard let workspace, let vaultIdentifier, let root = workspace.folderAccess?.root else { return [:] }
        let plugins = pluginsEnabledToRun
        let fingerprints = await Self.fingerprints(of: plugins, root: root)
        let waiting = startRecord(for: vaultIdentifier).waitingPlugins(among: plugins.map(\.id), fingerprints: fingerprints,
                                                                       viewTypesToRestore: viewTypesToRestoreInEveryWindow,
                                                                       showsVaultStyles: workspace.showsVaultStyles)
        startLearning.inlineQueryPrefixes = []
        if waiting["dataview"]?.drawsSections == true {
            let settings = root.appendingPathComponent(".obsidian/plugins/dataview/data.json")
            startLearning.inlineQueryPrefixes = await Task.detached {
                CommunityPluginStartRecord.dataviewInlineQueryPrefixes(settings: try? Data(contentsOf: settings)) // none: its defaults
            }.value
        }
        return waiting
    }

    // MARK: First uses

    /// Whether a plugin seen registering `viewType` is still to load: it waits for its first use, or its turn has not come.
    func hasPluginStillToLoad(showing viewType: String) -> Bool {
        waitingPlugins.merging(startingPlugins) { waiting, _ in waiting }.contains { pluginIdentifier, entry in
            (loadStates[pluginIdentifier] == .notStarted || loadStates[pluginIdentifier] == .loading)
                && CommunityPluginStartRecord.details(of: entry.activities, after: "registersView:").contains(viewType)
        }
    }

    /// Whether any plugin that is on waits for its first use.
    var isWaitingForFirstUse: Bool { !waitingPlugins.isEmpty }

    /// Starts those of `pluginIdentifiers` that wait for their first use, with the plugins they were seen using, and
    /// returns when they have loaded; at once when none of them waits or is starting. The other plugins go on waiting.
    /// Nothing a start itself waits for may call this, or the start would wait for itself.
    func startForFirstUse(of pluginIdentifiers: Set<String>) async {
        let neededPlugins = startForFirstUseSoon(of: pluginIdentifiers)
        for pluginIdentifier in neededPlugins where startingPlugins[pluginIdentifier] != nil {
            await withCheckedContinuation { continuation in startLearning.startWaiters[pluginIdentifier, default: []].append(continuation) }
        }
    }

    /// `startForFirstUse(of:)` from a place that cannot wait for it, such as a view deciding what it shows.
    /// - Returns: The plugins needed: those asked for and the ones they use.
    @discardableResult
    func startForFirstUseSoon(of pluginIdentifiers: Set<String>) -> Set<String> {
        guard !waitingPlugins.isEmpty || !startingPlugins.isEmpty else { return [] }
        let recordedPlugins = CommunityPluginStartRecord(plugins: waitingPlugins.merging(startingPlugins) { waiting, _ in waiting })
        let neededPlugins = recordedPlugins.withPluginsTheyUse(pluginIdentifiers)
        if !neededPlugins.isDisjoint(with: waitingPlugins.keys) { startWaitingPlugins(neededPlugins) }
        return neededPlugins
    }

    /// The plugins a drawing needs: the owner of its code block's language, or for a section every one that draws sections.
    func pluginsDrawing(_ kind: CommunityPluginReadingBlockRequest.Kind) -> Set<String> {
        switch kind {
        case .codeBlock(let language): codeBlockLanguageOwners[language].map { owner in [owner] } ?? []
        case .section: Set(postProcessingPluginIdentifiers)
        case .view, .embeddedBasesView: []
        }
    }

    /// The plugins waiting or starting that offered a base view of `viewType` when they last ran.
    func waitingPlugins(offeringBasesView viewType: String) -> Set<String> {
        Set(waitingPlugins.merging(startingPlugins) { waiting, _ in waiting }.filter { _, entry in entry.basesViewTypes.contains(viewType) }.keys)
    }

    /// The waiting plugins seen handling `obsidian://` links with `action`.
    func waitingPlugins(openingLinksWith action: String) -> Set<String> {
        Set(waitingPlugins.filter { _, entry in entry.activities.contains("opensLinks:" + action) }.keys)
    }

    /// The focused note changed while plugins wait: a note with a waiting plugin's blocks, or an inline query of Dataview's,
    /// starts that plugin as it opens, in any view, rather than when it is first drawn.
    func startForFirstUseIfTheActiveNoteUsesThem() {
        guard isWaitingForFirstUse, let text = workspace?.markdownSession?.text else { return }
        let waitingOwners = codeBlockLanguageOwners.filter { _, owner in waitingPlugins[owner] != nil }
        startForFirstUseSoon(of: CommunityPluginStartRecord.pluginsUsed(inNote: text, languageOwners: waitingOwners,
                                                                        inlineQueryPrefixes: startLearning.inlineQueryPrefixes))
    }

    /// The vault shows a theme or snippets from now on: the waiting plugins that style the page start, for their styles.
    func startPluginsThatStyleNotesIfNeeded() {
        guard isWaitingForFirstUse, workspace?.showsVaultStyles == true else { return }
        startForFirstUseSoon(of: Set(waitingPlugins.filter { _, entry in entry.activities.contains("styles") }.keys))
    }

    /// The waiting plugins as the runtime lists them (`waitForFirstUse`), for plugins that ask for them.
    func waitingPluginDescriptions() -> [CommunityPluginWaitingDescription] {
        inventory.plugins.compactMap { plugin in
            guard let entry = waitingPlugins[plugin.id] else { return nil }
            return CommunityPluginWaitingDescription(manifestText: String(decoding: plugin.manifest.manifestData, as: UTF8.self),
                                                     globalNames: CommunityPluginStartRecord.details(of: entry.activities, after: "setsGlobal:").sorted())
        }
    }

    // MARK: Learning

    func pluginDid(_ activity: String, pluginIdentifier: String) {
        // A running plugin asked for a waiting one: it starts now, and next time with the plugin that uses it.
        if activity.hasPrefix("uses:") { startForFirstUseSoon(of: [String(activity.dropFirst("uses:".count))]) }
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
            entry.basesViewTypes = pluginBasesViews.values.filter { registration in registration.pluginIdentifier == pluginIdentifier }.map(\.viewType).sorted()
            record.plugins[pluginIdentifier] = loadedContributions.recording(pluginIdentifier, in: entry)
        }
        // Plugins no longer installed are forgotten.
        let installed = Set(inventory.plugins.map(\.id))
        record.plugins = record.plugins.filter { pluginIdentifier, _ in installed.contains(pluginIdentifier) }
        record.stylesPage = !pluginBodyClasses.isEmpty || !pluginBodyStyle.isEmpty
        guard let data = try? JSONEncoder().encode(record) else { return } // not kept: the plugins start with the vault
        recordDefaults.set(data, forKey: Self.startRecordKey(for: vaultIdentifier))
    }
}

extension WorkspaceModel {
    /// Whether notes show the vault's theme or snippets, and with them what plugins add to the page's styles.
    var showsVaultStyles: Bool {
        preferences.usesVaultTheme && (!appearance.settings.cssTheme.isEmpty || !appearance.settings.enabledCssSnippets.isEmpty)
    }

    /// Whether the layout restored for this vault holds plugin views, which their plugins show when they start.
    var hasPluginViewsToRestore: Bool { !pluginViewTypesToRestore.isEmpty }

    /// The types of the plugin views the restored layout holds that no plugin shows yet.
    var pluginViewTypesToRestore: Set<String> {
        let tabViewTypes = tabDocuments.values.compactMap { document in document.pluginViewIdentifier == nil ? document.restorablePluginView?.viewType : nil }
        let shownInSidebar = Set(communityPlugins.sidebarViews.map(\.viewType))
        return Set(tabViewTypes).union(restorableSidebarPluginViews.views.map(\.viewType).filter { viewType in !shownInSidebar.contains(viewType) })
    }
}
