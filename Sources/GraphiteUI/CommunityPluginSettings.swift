/**
 * File: CommunityPluginSettings.swift
 * -----------------------------------
 * Layer: UI
 * Description: Settings > Community Plugins: turning plugins on for the vault, installing, browsing and removing them.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.20
 * Date: 01/01/2027
 */

import SwiftUI
import GraphiteCore

/// Settings › Community plugins, laid out like Obsidian's: turning plugins on for the
/// vault, installing them, and each installed plugin with its switch, what it needs that
/// Graphite lacks, and its options.
struct CommunityPluginsSettingsPage: View {
    @Bindable var workspace: WorkspaceModel
    let showOptions: (String) -> Void
    @State private var isBrowsing = false
    @State private var repository = ""
    @State private var installationMessage: String?
    @State private var isInstalling = false
    @State private var pluginToRemove: InstalledCommunityPlugin?
    /// The plugins that would run, while the person is asked whether to turn plugins on.
    @State private var pluginsToConfirm: [InstalledCommunityPlugin]?

    private var host: CommunityPluginHost { workspace.communityPlugins }

    /// Turning plugins on runs the code of those the vault already enabled (a vault copied from
    /// Obsidian), so they are named first, as Obsidian asks before it leaves restricted mode.
    private func setTurnedOn(_ isTurnedOn: Bool) {
        Task {
            guard isTurnedOn else {
                await host.setTurnedOnForVault(false)
                return
            }
            await host.reloadInventory()
            let plugins = host.pluginsEnabledToRun
            if plugins.isEmpty { await host.setTurnedOnForVault(true) } else { pluginsToConfirm = plugins }
        }
    }

    var body: some View {
        Form {
            if workspace.store == nil { SettingsNeedAVault(what: "community plugins") }
            Section {
                Toggle("Turn On Community Plugins", isOn: Binding(get: { host.isTurnedOnForVault }, set: setTurnedOn))
            } footer: {
                Text("Community plugins are made by other people. Graphite does not check them, and they have no age rating. A plugin runs code that can read and change every file in this vault and reach the internet. Turn on only plugins you trust. They are the same plugins Obsidian uses, and they keep their settings in the vault's .obsidian folder.")
                    .formFooterAlignment()
            }
            if host.isTurnedOnForVault {
                installSection
                installedSection
            }
        }
        .navigationTitle("Community Plugins")
        .task { await host.reloadInventory(readsPluginCode: true) }
        .confirmationDialog("Turn on community plugins?", isPresented: Binding(get: { pluginsToConfirm != nil },
            set: { isPresented in if !isPresented { pluginsToConfirm = nil } }),
                            titleVisibility: .visible, presenting: pluginsToConfirm) { _ in
            Button("Turn On and Run Them") { Task { await host.setTurnedOnForVault(true) } }
            Button("Cancel", role: .cancel) {}
        } message: { plugins in
            Text(CommunityPluginTurningOn.question(naming: plugins.map(\.manifest.name)))
        }
        .sheet(isPresented: $isBrowsing) {
            CommunityPluginBrowser(workspace: workspace)
                .tint(workspace.accentColor)
        }
        .confirmationDialog("Remove plugin?", isPresented: Binding(get: { pluginToRemove != nil }, set: { isPresented in if !isPresented { pluginToRemove = nil } }),
                            presenting: pluginToRemove) { plugin in
            Button("Remove “\(plugin.manifest.name)”", role: .destructive) { Task { await host.uninstall(plugin) } }
        } message: { plugin in
            Text("Its folder, \(plugin.folder.rawValue), is removed the way this vault deletes files. Its settings go with it.")
        }
    }

    private var installSection: some View {
        Section {
            Button("Browse Community Plugins…", systemImage: "square.grid.2x2") { isBrowsing = true }
            HStack {
                TextField(SettingsDevice.current.text(onPhone: "Address on GitHub, such as author/plugin", elsewhere: "GitHub repository, owner/name"),
                          text: $repository)
                    .autocorrectionDisabled()
                    #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                    #endif
                Button("Install") { Task { await installFromRepository() } }
                    .disabled(isInstalling || CommunityPluginInstaller.repository(typedAs: repository) == nil)
            }
            if isInstalling { ProgressView() }
            if let installationMessage { Text(installationMessage).font(.callout).foregroundStyle(.secondary) }
            Button("Reload Plugins", systemImage: "arrow.clockwise") { Task { await host.restartPlugins() } }
        } header: {
            Text("Install")
        } footer: {
            Text(SettingsDevice.current.text(
                onPhone: "Plugins come from Obsidian's community directory or from GitHub. A plugin Obsidian installed in this vault appears here too.",
                elsewhere: "Plugins come from Obsidian's community directory or a GitHub repository's releases. A plugin copied into "
                    + ".obsidian/plugins by Obsidian or another app appears here too."))
                .formFooterAlignment()
        }
    }

    private var installedSection: some View {
        Section {
            if host.inventory.plugins.isEmpty {
                Text("No plugins are installed in this vault.").foregroundStyle(.secondary)
            }
            ForEach(host.inventory.plugins) { plugin in
                InstalledCommunityPluginRow(host: host, plugin: plugin, showOptions: { showOptions(plugin.id) }, remove: { pluginToRemove = plugin })
            }
            ForEach(host.inventory.unreadableFolders) { folder in
                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.folder.name)
                    Text(folder.reason).font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Installed Plugins")
        } footer: {
            Group {
                Text("These switches choose the plugins Graphite runs. Obsidian keeps its own choice, so a plugin can be on in one app and off in the other. "
                    + CommunityPluginPlatformWording.footer(deviceName: CommunityPluginPlatformWording.currentDeviceName))
            }
            .explanatoryFooterText()
        }
    }

    private func installFromRepository() async {
        guard let store = workspace.store, let repository = CommunityPluginInstaller.repository(typedAs: repository) else { return }
        isInstalling = true
        defer { isInstalling = false }
        do {
            let installation = try await CommunityPluginInstaller(store: store).install(repository: repository, expectedIdentifier: nil)
            await host.reloadInventory()
            let pluginIdentifier = installation.manifest.identifier
            let installed = "Installed \(installation.manifest.name) \(installation.manifest.version)."
                + (installation.isOlderReleaseForCompatibility ? " This is an older release: the newest needs a newer plugin API than Graphite provides." : "")
            installationMessage = CommunityPluginTurningOn.installationOutcome(
                installed, compatibility: host.inventory.plugins.first { plugin in plugin.id == pluginIdentifier }?.compatibility,
                isTurnedOn: host.enabledList.isEnabled(pluginIdentifier), isRunning: host.loadStates[pluginIdentifier] == .loaded)
            self.repository = ""
        } catch {
            installationMessage = error.localizedDescription
        }
    }
}

/// One installed plugin: its switch, its state, and what it reached that Graphite lacks.
private struct InstalledCommunityPluginRow: View {
    let host: CommunityPluginHost
    let plugin: InstalledCommunityPlugin
    let showOptions: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { host.enabledList.isEnabled(plugin.id) }, set: { isEnabled in Task { await host.setEnabled(plugin, isEnabled) } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plugin.manifest.name)
                    Text([plugin.manifest.version.isEmpty ? nil : "Version \(plugin.manifest.version)", plugin.manifest.author.isEmpty ? nil : "by \(plugin.manifest.author)"]
                        .compactMap { part in part }.joined(separator: " "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(!plugin.compatibility.canLoad && !host.enabledList.isEnabled(plugin.id))
            if !plugin.manifest.summary.isEmpty {
                Text(plugin.manifest.summary).font(.callout).foregroundStyle(.secondary)
            }
            platformLine
            if let status = statusText {
                Label(status, systemImage: statusSymbol).font(.caption).foregroundStyle(statusColor)
            }
            whatGraphiteLacks
            ForEach(host.runtimeProblems[plugin.id] ?? [], id: \.self) { problem in
                Text(problem).font(.caption).foregroundStyle(GraphiteChrome.warningText)
            }
            HStack(spacing: 16) {
                if host.pluginsWithSettings.contains(plugin.id) {
                    Button("Options", systemImage: "gearshape", action: showOptions)
                }
                Spacer()
                CommunityPluginReportLink(manifest: plugin.manifest)
                Button("Remove", systemImage: "trash", role: .destructive, action: remove)
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(.vertical, 4)
    }

    /// Whether the plugin runs on this device: desktop-only plugins do not.
    private var platformLine: some View {
        let line = CommunityPluginPlatformWording.line(for: plugin.compatibility, deviceName: CommunityPluginPlatformWording.currentDeviceName)
        return Label(line.text, systemImage: line.systemImage)
            .font(.caption).foregroundStyle(line.runsHere ? Color.secondary : GraphiteChrome.warningText)
            .accessibilityIdentifier("pluginPlatform-\(plugin.id)")
    }

    /// What Graphite does itself instead, and what of the plugin cannot work in Graphite.
    @ViewBuilder private var whatGraphiteLacks: some View {
        if let graphiteDoesIt = CommunityPluginList.pluginsGraphiteDoesItself[plugin.id] {
            Text(graphiteDoesIt + " Off in Graphite unless switched on here; Obsidian keeps its own choice.")
                .font(.caption).foregroundStyle(.secondary)
        }
        if !desktopModules.isEmpty {
            Text("Parts that use " + desktopModules.joined(separator: ", ") + " work only in Obsidian's desktop app.")
                .font(.caption).foregroundStyle(.secondary)
        }
        if !limitations.isEmpty {
            Text("Not available in Graphite: " + limitations.joined(separator: "; ") + ".")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var state: CommunityPluginLoadState { host.loadStates[plugin.id] ?? .notStarted }

    private var statusText: String? {
        switch state {
        case .notStarted:
            if !host.enabledList.isEnabled(plugin.id) { nil }
            else if host.waitingPlugins[plugin.id] != nil { "Starts when first used." }
            else { "Starts when community plugins run." }
        case .loading: "Starting…"
        case .loaded: "Running"
        case .notLoadable(let reason): plugin.compatibility.blockers.contains(.desktopOnly) ? nil : reason
        case .failed(let reason): "Did not start: " + reason
        }
    }

    private var statusSymbol: String {
        switch state {
        case .loaded: "checkmark.circle"
        case .failed, .notLoadable: "exclamationmark.triangle"
        default: "circle.dashed"
        }
    }

    private var statusColor: Color {
        switch state {
        case .loaded: .green
        case .failed, .notLoadable: GraphiteChrome.warningText
        default: .secondary
        }
    }

    /// The Node.js and Electron modules the plugin's code mentions, once each. Plugins built for
    /// desktop and mobile load without them; only what uses them stops working.
    private var desktopModules: [String] {
        var names: [String] = []
        for module in plugin.compatibility.missingModules where module.kind == .desktopOnly {
            let name = module.name.hasPrefix("node:") ? String(module.name.dropFirst("node:".count)) : module.name
            if !names.contains(name) { names.append(name) }
        }
        return names.map { name in "“\(name)”" }
    }

    /// What the plugin's code asks for, and what it reached while running, that Graphite lacks.
    private var limitations: [String] {
        let modules = plugin.compatibility.missingModules.filter { module in module.kind != .desktopOnly }.map { module in "“\(module.name)”" }
        let reachedModules = Set(plugin.compatibility.missingModules.map { module in "Module “\(module.name)”" })
        return modules + (host.unsupportedFeatures[plugin.id] ?? []).filter { feature in !reachedModules.contains(feature) }
    }
}

/// A plugin's own settings tab, drawn by the plugin on the plugin panel, inline here.
struct CommunityPluginOptionsPage: View {
    let host: CommunityPluginHost
    let pluginIdentifier: String
    /// The window whose Settings these are.
    let window: ObjectIdentifier
    @State private var hasSettings = true
    @State private var pageIdentifier = UUID()
    @State private var isOnScreen = false

    private var drawnPage: DrawnPage {
        DrawnPage(pluginIdentifier: pluginIdentifier, givesWayToDialog: host.isPanelPresented, hasPluginPage: host.optionsPlace == place)
    }
    private var place: CommunityPluginOptionsPlace { CommunityPluginOptionsPlace(page: pageIdentifier, window: window) }

    var body: some View {
        Group {
            if host.isPanelPresented {
                // The plugins have one page, and the dialog over a note has it.
                ContentUnavailableView("Dialog Open", systemImage: "puzzlepiece.extension",
                                       description: Text("A plugin’s dialog is open in another window. These options show again once it closes."))
            } else if let optionsPlace = host.optionsPlace, optionsPlace != place {
                // So have the options opened last, of two windows' Settings.
                ContentUnavailableView("Options Open Elsewhere", systemImage: "puzzlepiece.extension",
                                       description: Text("A plugin’s options are open in another window. These show again once those close."))
            } else if hasSettings {
                CommunityPluginWebViewContainer(host: host)
            } else {
                ContentUnavailableView("No Options", systemImage: "puzzlepiece.extension", description: Text("This plugin has no settings, or it is not running."))
            }
        }
        .navigationTitle(host.pluginName(of: pluginIdentifier) ?? pluginIdentifier)
        .onAppear {
            isOnScreen = true
            host.optionsDidOpen(at: place)
        }
        .onChange(of: host.optionsPlace) { _, optionsPlace in
            if optionsPlace == nil, isOnScreen { host.optionsDidOpen(at: place) }
        }
        .task(id: drawnPage) {
            guard !host.isPanelPresented, host.optionsPlace == place else { return }
            host.isPanelShownInline = true
            let pluginHasSettings = await host.showSettings(of: pluginIdentifier)
            guard !Task.isCancelled else { // Another plugin's page may have opened meanwhile, or a dialog taken the page.
                if !host.isPanelShownInline { host.hideSettings() }
                return
            }
            hasSettings = pluginHasSettings
            // Without the plugins' web view this page shows no dialog either, so the window of notes does.
            if !hasSettings { host.isPanelShownInline = false }
        }
        .onDisappear {
            isOnScreen = false
            host.optionsDidClose(at: place)
        }
    }

    private struct DrawnPage: Equatable {
        let pluginIdentifier: String
        let givesWayToDialog: Bool
        let hasPluginPage: Bool
    }
}

/// Graphite's own plugins (`Plugins/graphite-plugins.json`), then Obsidian's community directory, searchable, with
/// installation.
struct CommunityPluginBrowser: View {
    @Bindable var workspace: WorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var graphiteEntries: [CommunityPluginDirectoryEntry] = []
    @State private var entries: [CommunityPluginDirectoryEntry] = []
    @State private var query = ""
    /// What the lists show for `query`.
    @State private var matches = CommunityPluginMatches()
    @State private var loadingProblem: String?
    @State private var isLoading = true
    @State private var installingIdentifier: String?
    /// The plugins installed or updated while the browser is open, whose buttons say so rather than offer an update.
    @State private var installedIdentifiers: Set<String> = []
    @State private var outcomes: [String: String] = [:]

    private var host: CommunityPluginHost { workspace.communityPlugins }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Obsidian's community plugins are made by other people. Graphite does not check them, and they have no age rating.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if !matches.graphiteEntries.isEmpty {
                    Section("Graphite") {
                        ForEach(matches.graphiteEntries) { entry in row(for: entry) }
                    }
                }
                Section {
                    if let loadingProblem { Text(loadingProblem).foregroundStyle(.secondary) }
                    ForEach(matches.entries) { entry in row(for: entry) }
                    // Where the directory's rows will arrive, so no row already shown moves when it goes.
                    if isLoading { ProgressView().frame(maxWidth: .infinity) }
                } header: {
                    if !graphiteEntries.isEmpty { Text("Obsidian's Community Plugins") }
                }
            }
            .searchable(text: $query, prompt: "Search community plugins")
            .navigationTitle("Community Plugins")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await loadDirectory() }
            .task(id: query) { await showMatches() }
        }
        .sheetMinimumSize(width: 480, height: 520)
    }

    private func row(for entry: CommunityPluginDirectoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name).font(.headline)
                    Text("by \(entry.author)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                installButton(for: entry)
                CommunityPluginAboutMenu(entry: entry)
            }
            Text(entry.description).font(.callout).foregroundStyle(.secondary)
            if let outcome = outcomes[entry.id] { Text(outcome).font(.caption) }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private func installButton(for entry: CommunityPluginDirectoryEntry) -> some View {
        let phase = CommunityPluginInstallPhase(isInstalled: host.inventory.plugins.contains { plugin in plugin.id == entry.id },
                                                isInstalling: installingIdentifier == entry.id, wasJustInstalled: installedIdentifiers.contains(entry.id))
        CommunityPluginInstallButton(phase: phase, isOtherInstalling: installingIdentifier != nil) { Task { await install(entry) } }
    }

    private func loadDirectory() async {
        guard let store = workspace.store else { return }
        isLoading = true
        defer { isLoading = false }
        let installer = CommunityPluginInstaller(store: store)
        // Both are asked for at once. Graphite's list is small and shown first; Obsidian's is loaded whatever becomes of it.
        async let directory = installer.directory()
        graphiteEntries = await installer.graphitePlugins()
        await showMatches()
        do {
            entries = try await directory
            await showMatches()
            loadingProblem = nil
        } catch {
            loadingProblem = "Obsidian's plugin directory could not be loaded. " + error.localizedDescription
        }
    }

    /// Lists what matches the search, unless something else was typed or another list arrived meanwhile, which is searched in turn.
    private func showMatches() async {
        let searchedQuery = query, searchedCounts = [graphiteEntries.count, entries.count]
        let found = await CommunityPluginMatches.search(graphiteEntries: graphiteEntries, entries: entries, for: searchedQuery)
        if searchedQuery == query, searchedCounts == [graphiteEntries.count, entries.count] { matches = found }
    }

    private func install(_ entry: CommunityPluginDirectoryEntry) async {
        guard let store = workspace.store else { return }
        installingIdentifier = entry.id
        defer { installingIdentifier = nil }
        do {
            let installation = try await CommunityPluginInstaller(store: store).install(repository: entry.repo, expectedIdentifier: entry.id)
            await host.reloadInventory()
            let compatibility = host.inventory.plugins.first { plugin in plugin.id == entry.id }?.compatibility
            var outcome = "Installed version \(installation.manifest.version)."
            if installation.isOlderReleaseForCompatibility { outcome += " An older release, because the newest needs a newer plugin API than Graphite provides." }
            installedIdentifiers.insert(entry.id)
            outcomes[entry.id] = CommunityPluginTurningOn.installationOutcome(outcome, compatibility: compatibility,
                isTurnedOn: host.enabledList.isEnabled(entry.id), isRunning: host.loadStates[entry.id] == .loaded)
        } catch {
            outcomes[entry.id] = error.localizedDescription
        }
    }
}

/// What Settings says when a plugin starts to run or changes.
@MainActor enum CommunityPluginTurningOn {
    static func question(naming pluginNames: [String]) -> String {
        "These plugins are made by other people and have no age rating. "
            + "They will run now, and can read and change every file in this vault and reach the internet: "
            + pluginNames.joined(separator: ", ") + "."
    }

    /// After installing or updating: a plugin already running keeps its old code until plugins reload.
    static func installationOutcome(_ installed: String, compatibility: CommunityPluginCompatibility?, isTurnedOn: Bool, isRunning: Bool) -> String {
        if let compatibility, !compatibility.canLoad { return installed + " " + CommunityPluginHost.describe(compatibility) }
        if isRunning { return installed + " The old version keeps running until you tap Reload Plugins." }
        return installed + (isTurnedOn ? " It runs the next time plugins start." : " Turn it on in Community Plugins.")
    }
}
