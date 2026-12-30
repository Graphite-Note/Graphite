/**
 * File: CommunityPluginHost.swift
 * -------------------------------
 * Layer: UI
 * Description: Runs the open vault's Obsidian community plugins in a web view and answers what they ask of
 *              Graphite.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.46
 * Date: 30/12/2026
 */

import Foundation
import Observation
import OSLog
import WebKit
import GraphiteCore
import GraphiteApple
#if canImport(UIKit)
import UIKit
#endif

/// A command a community plugin added, as Graphite's command palette lists it.
struct CommunityPluginCommand: Identifiable, Equatable {
    /// Obsidian's identifier, `<plugin id>:<command id>`.
    let id: String
    /// Obsidian's name, `<plugin name>: <command name>`.
    let name: String
    /// Editor commands need a note open for editing.
    let needsEditor: Bool
    let pluginIdentifier: String?
    /// The shortcuts the plugin declared (`hotkeys`), which the vault's `hotkeys.json` can change.
    var defaultCombinations: [KeyCombination] = []
}

/// A plugin's ribbon button, offered in the command palette (Obsidian mobile keeps the
/// ribbon in a menu too).
struct CommunityPluginRibbonAction: Identifiable, Equatable {
    let id: String
    let pluginIdentifier: String
    let title: String
}

/// A view a plugin opened (an `ItemView` in a leaf): shown in Graphite's sidebar when the
/// plugin put it in one of Obsidian's sidebars, in a tab otherwise.
struct CommunityPluginView: Identifiable, Equatable {
    enum Placement: String {
        /// `split`: beside the note, on the other side of Graphite's split (Mind Map).
        case sidebar, tab, split
    }

    /// The leaf's identifier in the runtime.
    let id: String
    let title: String
    let viewType: String
    /// The view's icon, a Lucide name as Obsidian gives it.
    let icon: String
    let placement: Placement
    /// A view of a file (Excalidraw's drawing): shown live, so drags, Pencil and typing reach
    /// the plugin directly. Other views are shown as copies.
    var isLive = false
    /// The file a live view shows, so opening the file again brings its tab forward.
    var filePath: String?
    /// The view's state as JSON (`getState`), kept so the view opens again after a restart.
    var state: String?
}

/// What happened when Graphite tried to run a plugin.
enum CommunityPluginLoadState: Equatable {
    case notStarted
    case loading
    case loaded
    /// Graphite did not try: the reason says why (desktop only, needs a newer API…).
    case notLoadable(String)
    case failed(String)
}

/// Why the runtime gave no answer.
enum CommunityPluginRuntimeError: Error, LocalizedError, Equatable {
    case didNotAnswerInTime

    var errorDescription: String? {
        switch self {
        case .didNotAnswerInTime: "Community plugins did not answer in time."
        }
    }
}

/// The first of several outcomes of a message: its answer, or giving up. The answer stays
/// on the main actor, since it holds values that are not `Sendable`.
@MainActor
private final class FirstOutcome {
    typealias Outcome = Result<[String: Any], any Error>
    private(set) var outcome: Outcome?
    var continuation: CheckedContinuation<Void, Never>?

    func finish(with firstOutcome: Outcome) {
        guard outcome == nil else { return }
        outcome = firstOutcome
        continuation?.resume()
        continuation = nil
    }
}

/// Resumes a continuation once, whichever of several tasks finishes first.
@MainActor
private final class SingleResumption {
    private var continuation: CheckedContinuation<Void, Never>?

    init(_ continuation: CheckedContinuation<Void, Never>) {
        self.continuation = continuation
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}

/// Runs the open vault's Obsidian community plugins. The plugins run in a web view, as on
/// Obsidian mobile, inside Graphite's runtime for the `obsidian` module
/// (`Resources/CommunityPluginRuntime`). Their JavaScript runs in WebKit's content process,
/// never on the app's main thread. Everything they do to the vault goes through
/// `CommunityPluginVaultBridge`; editor changes go through the note's session, so they can
/// be undone; their interface appears on the plugin panel.
///
/// Plugins run only after the person turns community plugins on for the vault (Obsidian's
/// restricted mode), and only those enabled in Graphite's list (`.graphite/community-plugins.json`, or
/// Obsidian's `.obsidian/community-plugins.json` until Graphite has one).
/// What plugins did, in the unified log (subsystem `com.graphite.study`, category
/// `CommunityPlugins`): each load's outcome, each failure after loading and each feature
/// Graphite lacks. Messages can name notes, so they are public only in Debug builds.
private let communityPluginLog = Logger(subsystem: "com.graphite.study", category: "CommunityPlugins")

private func logCommunityPlugin(_ pluginIdentifier: String, _ event: String, _ detail: String) {
    #if DEBUG
    communityPluginLog.notice("\(pluginIdentifier, privacy: .public) \(event, privacy: .public): \(detail, privacy: .public)")
    #else
    communityPluginLog.notice("\(pluginIdentifier, privacy: .public) \(event, privacy: .public): \(detail, privacy: .private)")
    #endif
}

@MainActor @Observable
final class CommunityPluginHost {
    // MARK: What the interface shows

    private(set) var vaultIdentifier: UUID?
    private(set) var inventory = CommunityPluginInventory(plugins: [], unreadableFolders: [])
    private(set) var enabledList = CommunityPluginList()
    private(set) var loadStates: [String: CommunityPluginLoadState] = [:]
    /// Features each plugin reached that Graphite lacks, in the order they were reached.
    private(set) var unsupportedFeatures: [String: [String]] = [:]
    /// Errors plugins hit after loading, newest last, a few per plugin.
    private(set) var runtimeProblems: [String: [String]] = [:]
    private(set) var pluginsWithSettings: Set<String> = []
    private(set) var commands: [CommunityPluginCommand] = []
    private(set) var ribbonActions: [CommunityPluginRibbonAction] = []
    var pluginViews: [CommunityPluginView] = []
    /// Views a plugin asked to show before the list that names them arrived; shown when it does.
    @ObservationIgnored private var revealsAwaitingTheirView: [(identifier: String, replacesCurrentTab: Bool)] = []
    private static let maximumRevealsAwaitingTheirView = 16
    var notices: [CommunityPluginNotice] = []
    var pendingMenu: CommunityPluginMenuRequest?
    /// The plugin panel as a sheet over the workspace.
    var isPanelPresented = false
    /// The window the panel or a menu was asked for in: the one in front at that moment. Every window on the vault shares
    /// this host and its one web view, so only that window shows them.
    var interfaceWindow: ObjectIdentifier?
    var panelTitle = ""
    /// The plugin view the sidebar of the window the plugins act on should show, as a plugin asked (`revealLeaf`).
    var sidebarViewRequest: CommunityPluginSidebarRequest?
    /// Whether the views open when Graphite last closed were opened again in this run; until
    /// then the saved layout keeps them as they were saved.
    @ObservationIgnored var hasRestoredViews = false
    /// The plugin whose options another part of the interface should show (`app.setting.openTabById`).
    var requestedSettingsPlugin: String?
    /// The window a plugin asked for them in (`showsRequestedSettings`); every window on the vault shares this host.
    @ObservationIgnored var requestedSettingsWindow: ObjectIdentifier?
    /// Where the runtime is between starting and stopping. While `stopping`, the plugins
    /// unload and close their views by themselves; that is not the person closing them. A
    /// start asked for meanwhile runs when the stop ends.
    enum RuntimePhase: Equatable {
        case stopped
        case running
        case stopping(startsAgain: Bool)

        var isStopping: Bool {
            if case .stopping = self { return true }
            return false
        }
    }
    private(set) var runtimePhase = RuntimePhase.stopped
    /// The enabled plugins that wait for their first use, as they only draw (`CommunityPluginStartOnFirstUse.swift`),
    /// with what each offered when it last ran, which stands in for it.
    private(set) var waitingPlugins: [String: CommunityPluginStartRecord.Plugin] = [:] { didSet { showContributions() } }
    /// The plugins on their way after a first use, whose recorded offers stand in until they have loaded.
    private(set) var startingPlugins: [String: CommunityPluginStartRecord.Plugin] = [:] { didSet { showContributions() } }
    /// What the loaded plugins offer, as the runtime sent it.
    @ObservationIgnored private(set) var loadedContributions = CommunityPluginContributions() { didSet { showContributions() } }
    /// The plugins this run has loaded or tried to load.
    @ObservationIgnored private var pluginsTriedInThisRun: Set<String> = []
    /// Whether plugins are loading one after another; one whose first use comes meanwhile is loaded after them.
    @ObservationIgnored private var isLoadingPlugins = false
    @ObservationIgnored var startLearning = CommunityPluginStartLearning()
    /// Whether a runtime exists, from its start until its stop has finished.
    var isRuntimeRunning: Bool { runtimePhase != .stopped }
    /// The host for views that may show what plugins draw, from the moment plugins are on for
    /// the vault: an embed told of no host until the runtime runs would call a view unsupported.
    var hostWhilePluginsAreOn: CommunityPluginHost? { isTurnedOnForVault || isRuntimeRunning ? self : nil }
    /// Code block languages plugins draw (`registerMarkdownCodeBlockProcessor`); the reading
    /// view draws blocks in them through their plugin.
    private(set) var codeBlockLanguages: Set<String> = []
    /// The plugin that draws each code block language.
    @ObservationIgnored private(set) var codeBlockLanguageOwners: [String: String] = [:]
    /// Whether plugins add items to file and folder menus (`file-menu`, `files-menu`).
    private(set) var hasFileMenuItems = false
    /// Whether plugins add items to the note editor's menu (`editor-menu`).
    private(set) var hasEditorMenuItems = false
    /// Whether plugins suggest as the person types in a note (`EditorSuggest`).
    private(set) var hasEditorSuggestions = false
    /// Whether plugins listen for typing in a note (`editor-change`).
    private(set) var hasEditorChangeListeners = false
    /// Whether plugins listen for pastes and drops into a note (`editor-paste`, `editor-drop`).
    private(set) var hasPasteListeners = false
    private(set) var hasDropListeners = false
    /// Whether plugins listen for the pointer resting on links in notes (`hover-link`).
    @ObservationIgnored private(set) var hasHoverLinkListeners = false
    /// The cards of plugins' links in live views (`CommunityPluginLinkHovers.swift`).
    @ObservationIgnored var liveLinkHovers = CommunityPluginLiveLinkHovers()
    /// File extensions plugins show in a view of their own (`registerExtensions`), lowercased,
    /// with the view's type.
    private(set) var pluginFileExtensions: [String: String] = [:]
    /// Whether a plugin shows some notes in a view of its own (it patched `setViewState`, as
    /// Excalidraw does for its drawings), so Graphite asks before opening a note.
    private(set) var pluginsTakeOverNotes = false
    /// Bases view types plugins registered (`registerBasesView`), by type.
    private(set) var pluginBasesViews: [String: CommunityPluginBasesViewRegistration] = [:]
    /// Whether the plugins of a vault that has them on are still starting: a base of a view type
    /// none has registered yet waits rather than calling it unsupported.
    private(set) var isStartingPlugins = false
    /// The leaves of plugins' base views embedded in notes (`CommunityPluginBasesEmbeds.swift`).
    @ObservationIgnored var embeddedBasesLeaves = CommunityPluginEmbeddedBasesLeaves()
    /// Options plugins' views asked to save in `.base` files, written one after another.
    @ObservationIgnored var basesViewOptionSave: Task<Void, Never>?
    /// The plugin view shown live, in its tab, by the runtime's own web view (one at a time).
    var liveViewIdentifier: String?
    /// How each live view looked when another took the web view, shown in its tab (beside
    /// the live one in a split) until a tap makes it live again; its state stays in the page.
    var liveViewPictures: [String: CommunityPluginViewPicture] = [:]
    /// When the live view last changed: a view that has just gone live has not laid itself
    /// out at its tab's size yet, so no picture is kept of it.
    @ObservationIgnored var liveViewChangeTime = ContinuousClock.now
    /// Counts the times the panel or a settings page gave the web view back, so a live view's
    /// tab shows it again.
    var webViewReleaseCount = 0
    /// The latest change of the focused note sent to plugins, with the suggestions they
    /// answer for it; each waits for the one before, so plugins hear changes in order.
    @ObservationIgnored var typingRequest: (revision: Int, answer: Task<CommunityPluginSuggestion?, Never>)?
    @ObservationIgnored var lastTypingRevision = 0
    /// Plugins that change how notes read (`registerMarkdownPostProcessor`); while there are
    /// any, the reading view offers each part of a note to them.
    private(set) var postProcessingPluginIdentifiers: [String] = []
    /// The page's style sheets, which copies of code blocks and views are shown with: the
    /// plugins' own, the vault's theme and snippets, and Style Settings' values.
    private(set) var pluginStyleSheets = ""
    /// The body classes and inline style plugins and themes set on the page (Style Settings,
    /// Minimal Theme Settings' schemes and options), which copies take too.
    private(set) var pluginBodyClasses = ""
    private(set) var pluginBodyStyle = ""
    /// The pending send of the vault's theme and snippets (`CommunityPluginThemes.swift`).
    @ObservationIgnored var styleUpdateTask: Task<Void, Never>?
    /// The theme in the plugins' page, or empty for none; set when the page is given its styles.
    var activeThemeName = ""
    /// The code blocks shown in notes, by identifier, to give them the plugin's changes.
    @ObservationIgnored var shownCodeBlocks: [String: CommunityPluginShownCodeBlock] = [:]
    /// The last copy of each code block drawn, kept while Graphite runs, so a block that
    /// scrolls back into view shows at once, at its height, while it is drawn again.
    @ObservationIgnored var lastCodeBlockCopies: [CommunityPluginReadingBlockRequest: CommunityPluginCodeBlockCopy] = [:]
    /// The kept copies, least recently drawn first.
    @ObservationIgnored var keptCopyOrder: [CommunityPluginReadingBlockRequest] = []

    // MARK: Ownership

    @ObservationIgnored private(set) weak var workspace: WorkspaceModel?
    /// Observed, so a panel showing it follows a restart to the new one.
    private(set) var webView: WKWebView?
    /// Reads plugins' folders and code, apart from the vault's own store: a large `main.js`
    /// must not hold up note opening and saving, which queue on that one.
    @ObservationIgnored private var pluginFilesStore: VaultStore?
    @ObservationIgnored private let moduleScanner = CommunityPluginModuleScanner()
    @ObservationIgnored let parkingPlaces = CommunityPluginParkingPlaces()
    /// Every window on the vault, `workspace` among them.
    @ObservationIgnored let windowsOnVault = NSHashTable<WorkspaceModel>.weakObjects()
    @ObservationIgnored private var restartLimit = CommunityPluginRestartLimit()
    @ObservationIgnored private let absence = ApplicationAbsence()
    @ObservationIgnored private var departureCountAtPageStart = 0
    @ObservationIgnored private var schemeHandler: CommunityPluginSchemeHandler?
    @ObservationIgnored let messageReceiver = CommunityPluginMessageReceiver()
    @ObservationIgnored private var bridge: CommunityPluginVaultBridge?
    @ObservationIgnored private var monitor: VaultMonitor?
    @ObservationIgnored private var secretStore: CommunityPluginSecretStore?
    /// Waiters for the runtime page to finish loading.
    @ObservationIgnored private var pageLoadWaiters: [CheckedContinuation<Void, Never>] = []
    @ObservationIgnored private var isPageLoaded = false
    @ObservationIgnored private var pageLoadFailure: String?
    /// The text each editor snapshot sent to the runtime was taken from, by identifier.
    @ObservationIgnored var editorSnapshots: [String: (path: VaultPath, text: String)] = [:]
    @ObservationIgnored var editorSnapshotOrder: [String] = []
    /// The changes reported to the running plugins' monitor, on their way to the main actor.
    @ObservationIgnored private var reportedVaultChanges: ReportedVaultChanges?
    @ObservationIgnored private var pendingVaultChanges: Set<URL> = []
    @ObservationIgnored private var vaultChangeTask: Task<Void, Never>?
    /// Set while a settings page shows the plugin panel inline, so a plugin's modal opens there, unless on the Mac another
    /// window is in front of Settings.
    @ObservationIgnored var isPanelShownInline = false
    /// The options page in Settings that has the plugins' one web view, when Settings are open in several windows.
    var optionsPlace: CommunityPluginOptionsPlace?
    /// The types of the saved sidebar views that are still opening again: they stay saved until they are open.
    @ObservationIgnored var sidebarViewTypesStillOpening: Set<String> = []
    /// How long the other views wait for one that opens again; a test waits less.
    @ObservationIgnored var viewRestoreTimeout = Duration.seconds(10)
    @ObservationIgnored private var appearance = "light"

    /// Where the person's consent to run this vault's plugins is kept.
    @ObservationIgnored private let consentDefaults: UserDefaults
    /// Where what plugins were seen doing is kept, beside the consent.
    var recordDefaults: UserDefaults { consentDefaults }

    /// `defaults` is where consent is kept; the workspace passes its own, and the default
    /// is for the tests written before it could (Phase 2 removes it).
    init(defaults: UserDefaults = .standard) {
        consentDefaults = defaults
        messageReceiver.host = self
        #if canImport(UIKit)
        messageReceiver.isWindowInFront = { [weak self] webView in self?.isInWindowActedOn(webView) ?? true }
        messageReceiver.showDialog = { [weak self] dialog, webView in
            await dialog.show(preferring: self?.platformWindowActedOn, orIn: webView.window)
        }
        #endif
    }

    // MARK: Consent

    private static func consentKey(for vaultIdentifier: UUID) -> String { "GraphiteCommunityPluginsTurnedOn." + vaultIdentifier.uuidString }

    /// Whether the person turned community plugins on for this vault, on this device, as
    /// Obsidian keeps "Turn on community plugins" on each device.
    private(set) var isTurnedOnForVault = false

    func setTurnedOnForVault(_ isTurnedOn: Bool) async {
        guard let vaultIdentifier, workspace != nil else { return }
        consentDefaults.set(isTurnedOn, forKey: Self.consentKey(for: vaultIdentifier))
        isTurnedOnForVault = isTurnedOn
        if isTurnedOn {
            await listAndStartPlugins() // not read at vault open while plugins were off
        } else {
            letNoPluginWait()
            await stopRuntime()
        }
    }

    /// Removes what Graphite kept on the device for a vault that left the vault list.
    static func forgetVault(_ vaultIdentifier: UUID, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: consentKey(for: vaultIdentifier))
        forgetStartRecord(of: vaultIdentifier, defaults: defaults)
        CommunityPluginSecretStore(vaultIdentifier: vaultIdentifier).removeAllSecrets()
        Task {
            // Removing a store before anything in the app has started WebKit crashes inside
            // WebKit (its main run loop is not set up yet); asking for the default store starts it.
            _ = WKWebsiteDataStore.default()
            try? await WKWebsiteDataStore.remove(forIdentifier: vaultIdentifier)
        }
    }

    // MARK: Vault lifecycle

    /// A vault opened: when the person has turned plugins on for it, its plugins are listed and
    /// run, apart from the vault's store, so the note being opened does not wait for them.
    /// Otherwise nothing is read until Settings › Community Plugins is opened or plugins are turned on.
    /// - Parameter loadsPlugins: False for another window on the open vault coming to the
    ///   front: the plugins act on it (its active editor, file list and alerts) from now on,
    ///   and nothing loads again (`CommunityPluginHosts`).
    func vaultDidOpen(_ workspace: WorkspaceModel, loadsPlugins: Bool = true) {
        self.workspace = workspace
        windowsOnVault.add(workspace)
        guard loadsPlugins else { return }
        vaultIdentifier = workspace.currentVaultIdentifier
        isTurnedOnForVault = vaultIdentifier.map { identifier in consentDefaults.bool(forKey: Self.consentKey(for: identifier)) } ?? false
        guard isTurnedOnForVault else { return }
        isStartingPlugins = true
        Task { await listAndStartPlugins() }
    }

    private func listAndStartPlugins() async {
        isStartingPlugins = true
        defer { isStartingPlugins = false }
        await reloadInventory()
        if runtimePhase == .stopped, isTurnedOnForVault {
            let plugins = await pluginsThatCanWait()
            // Plugins may have been turned off, or started, while the files of those here were read.
            if runtimePhase == .stopped, isTurnedOnForVault { waitingPlugins = stillEnabled(plugins) }
        }
        await startIfNeeded()
        startPluginsThatStyleNotesIfNeeded() // The vault's theme may have been read after it was decided which plugins wait.
    }

    /// Shows what the loaded plugins offer, with the recorded offers of those waiting or starting.
    private func showContributions() {
        let shown = loadedContributions.adding(waitingPlugins.merging(startingPlugins) { waiting, _ in waiting })
        if shown.commands != commands { commands = shown.commands }
        if shown.ribbonActions != ribbonActions { ribbonActions = shown.ribbonActions }
        if shown.codeBlockLanguageOwners != codeBlockLanguageOwners { codeBlockLanguageOwners = shown.codeBlockLanguageOwners }
        let languages = Set(shown.codeBlockLanguageOwners.keys)
        if languages != codeBlockLanguages { codeBlockLanguages = languages }
        if shown.postProcessingPluginIdentifiers != postProcessingPluginIdentifiers { postProcessingPluginIdentifiers = shown.postProcessingPluginIdentifiers }
        if shown.pluginsWithSettings != pluginsWithSettings { pluginsWithSettings = shown.pluginsWithSettings }
    }

    /// The plugins are turned off or left: none waits or is on its way any more.
    private func letNoPluginWait() {
        waitingPlugins = [:]
        finishStarting(Set(startingPlugins.keys))
    }

    /// The first use of `pluginIdentifiers`: those that wait load now, in the running page or in one that starts for them.
    func startWaitingPlugins(_ pluginIdentifiers: Set<String>) {
        guard workspace != nil else { return }
        let started = waitingPlugins.filter { pluginIdentifier, _ in pluginIdentifiers.contains(pluginIdentifier) }
        startingPlugins.merge(started) { _, latest in latest }
        waitingPlugins = waitingPlugins.filter { pluginIdentifier, _ in started[pluginIdentifier] == nil }
        if runtimePhase == .running, let webView {
            guard !isLoadingPlugins else { return } // The loading under way takes them up.
            isLoadingPlugins = true
            Task {
                await loadPluginsThatNoLongerWait(in: webView, finishingEach: true)
                if self.webView === webView { isLoadingPlugins = false }
            }
        } else {
            isStartingPlugins = true
            Task {
                await startIfNeeded()
                isStartingPlugins = false
                if runtimePhase == .stopped { finishStarting(Set(startingPlugins.keys)) } // It could not start.
            }
        }
    }

    /// Loads the enabled plugins that do not wait and that this run has not loaded yet, in the list's order, until none
    /// is left. With `finishingEach`, whatever waits for a plugin goes on as soon as that one has loaded, and what the
    /// plugins did is recorded at the end; the start of the runtime does both once the layout is ready.
    private func loadPluginsThatNoLongerWait(in pluginWebView: WKWebView, finishingEach: Bool) async {
        guard let root = workspace?.folderAccess?.root else { return }
        // Found again before each one: loading takes a while, and the person may turn plugins on or off meanwhile.
        while webView === pluginWebView, runtimePhase == .running, let plugin = nextPluginToLoad() {
            pluginsTriedInThisRun.insert(plugin.id)
            // What this run learns is recorded under the code it ran, read before the plugin loads its code and settings.
            let fingerprints = await Self.fingerprints(of: [plugin], root: root)
            startLearning.fingerprintsOfLoadingPlugins.merge(fingerprints) { _, latest in latest }
            guard webView === pluginWebView else { return }
            await load(plugin, isEnabledByPerson: false)
            guard finishingEach, webView === pluginWebView else { continue }
            if workspace?.hasPluginViewsToRestore == true { await workspace?.restorePluginViews() }
            await restoreViewsInEveryWindow()
            finishStarting([plugin.id])
        }
        guard finishingEach, webView === pluginWebView else { return }
        // Those left are not going to load: turned off or removed by another device. Whatever waits for them goes on.
        if runtimePhase == .running { finishStarting(Set(startingPlugins.keys)) }
        startLearning.fingerprints.merge(startLearning.fingerprintsOfLoadingPlugins) { _, latest in latest }
        startLearning.fingerprintsOfLoadingPlugins = [:]
        startRecordDidChange()
    }

    private func nextPluginToLoad() -> InstalledCommunityPlugin? {
        let next = inventory.plugins.first { plugin in
            enabledList.isEnabled(plugin.id) && waitingPlugins[plugin.id] == nil && !pluginsTriedInThisRun.contains(plugin.id)
        }
        // Of two folders holding the same plugin the last one runs, as in Obsidian.
        return next.flatMap { next in inventory.plugins.last { plugin in plugin.id == next.id } }
    }

    /// The plugins have loaded, or are not going to: their own offers stand alone, and whatever waited for them goes on.
    private func finishStarting(_ pluginIdentifiers: Set<String>) {
        let stillStarting = startingPlugins.filter { pluginIdentifier, _ in !pluginIdentifiers.contains(pluginIdentifier) }
        if stillStarting.count != startingPlugins.count { startingPlugins = stillStarting }
        for pluginIdentifier in pluginIdentifiers {
            for waiter in startLearning.startWaiters.removeValue(forKey: pluginIdentifier) ?? [] { waiter.resume() }
        }
    }

    /// The vault is being left: plugins unload first, as when Obsidian closes a vault.
    func vaultWillClose() async {
        // A start asked for while the runtime stops must not run in the vault being left.
        isTurnedOnForVault = false
        letNoPluginWait()
        await stopRuntime()
        inventory = CommunityPluginInventory(plugins: [], unreadableFolders: [])
        enabledList = CommunityPluginList()
        loadStates = [:]
        unsupportedFeatures = [:]
        runtimeProblems = [:]
        pluginFilesStore = nil
        vaultIdentifier = nil
        isTurnedOnForVault = false
    }

    /// Reads `.obsidian/plugins` and the enabled list again: the folders and manifests,
    /// which takes moments however large the plugins are.
    /// - Parameter readsPluginCode: Also finds the modules each plugin's code asks for, which
    ///   only Settings › Community Plugins shows, and only for code that changed.
    func reloadInventory(readsPluginCode: Bool = false) async {
        guard let store = workspace?.store else { return }
        do {
            let filesStore = pluginFilesStore(root: store.root)
            let listed = try await filesStore.installedCommunityPlugins()
            inventory = await moduleScanner.inventory(listed, root: store.root, isReadingCode: readsPluginCode)
            enabledList = try await store.communityPluginList()
        } catch {
            workspace?.errorMessage = "Graphite could not read this vault's community plugins. " + error.localizedDescription
        }
        // A plugin another device turned off or removed waits no longer, and offers nothing.
        let plugins = stillEnabled(waitingPlugins)
        if plugins.count != waitingPlugins.count { waitingPlugins = plugins }
        for (pluginIdentifier, plugin) in Dictionary(inventory.plugins.map { plugin in (plugin.id, plugin) }, uniquingKeysWith: { _, last in last }) {
            switch loadStates[pluginIdentifier] {
            case .loading?, .loaded?, .failed?: continue
            case .notLoadable? where plugin.compatibility.canLoad: pluginsTriedInThisRun.remove(pluginIdentifier) // Its files are all there now.
            case nil, .notStarted?, .notLoadable?: break
            }
            let state = plugin.compatibility.canLoad ? CommunityPluginLoadState.notStarted : .notLoadable(Self.describe(plugin.compatibility))
            if loadStates[pluginIdentifier] != state { loadStates[pluginIdentifier] = state }
        }
        startPluginsThatBecameWhole()
    }

    /// Loads the plugins turned on here that neither run nor wait: another device was updating or adding them, and a part of
    /// their files was missing when they were listed before. A start under way takes them up itself.
    private func startPluginsThatBecameWhole() {
        guard isTurnedOnForVault, !isStartingPlugins, !runtimePhase.isStopping, pluginsEnabledToRun.contains(where: { plugin in
            waitingPlugins[plugin.id] == nil && !pluginsTriedInThisRun.contains(plugin.id)
        }) else { return }
        startWaitingPlugins([])
    }

    private func pluginFilesStore(root: URL) -> VaultStore {
        if let pluginFilesStore, pluginFilesStore.root == root { return pluginFilesStore }
        let filesStore = VaultStore(root: root)
        pluginFilesStore = filesStore
        return filesStore
    }

    /// The plugins that would run if plugins were turned on, for the question asked first.
    var pluginsEnabledToRun: [InstalledCommunityPlugin] {
        inventory.plugins.filter { plugin in enabledList.isEnabled(plugin.id) && plugin.compatibility.canLoad }
    }

    /// Those of `plugins` that are still installed and turned on.
    private func stillEnabled(_ plugins: [String: CommunityPluginStartRecord.Plugin]) -> [String: CommunityPluginStartRecord.Plugin] {
        let enabledPlugins = Set(pluginsEnabledToRun.map(\.id))
        return plugins.filter { pluginIdentifier, _ in enabledPlugins.contains(pluginIdentifier) }
    }

    /// Starts the runtime when plugins are turned on and at least one is enabled that does not wait for its first use.
    /// It starts through the window the plugins act on now: one that was in front may have gone on to another vault.
    private func startIfNeeded() async {
        guard isTurnedOnForVault, let workspace, let store = workspace.store, let root = workspace.folderAccess?.root,
              let vaultIdentifier, workspace.currentVaultIdentifier == vaultIdentifier else { return }
        guard pluginsEnabledToRun.contains(where: { plugin in waitingPlugins[plugin.id] == nil }) else { return }
        if runtimePhase.isStopping {
            runtimePhase = .stopping(startsAgain: true)
            return
        }
        guard runtimePhase == .stopped else { return }
        runtimePhase = .running
        isLoadingPlugins = true
        pluginsTriedInThisRun = []
        startLearning.activities = [:]
        startLearning.fingerprints = [:]
        startLearning.fingerprintsOfLoadingPlugins = [:]
        // The runtime's own presenter: it hears Graphite's saves and other apps' changes,
        // and coordinating the plugins' writes with it keeps them from coming back as changes.
        // Plugins that waited for their first use read the vault as it is when they start.
        let reportedChanges = ReportedVaultChanges()
        reportedVaultChanges = reportedChanges
        let vaultMonitor = VaultMonitor(root: root, onChange: { [weak self] changedLocation in
            guard reportedChanges.add(changedLocation) else { return }
            Task { @MainActor in
                // Reports still under way when the plugins stopped are not the next run's.
                guard let self, self.reportedVaultChanges === reportedChanges else { return }
                self.vaultItemsDidChange(reportedChanges.takeAll(), root: root)
            }
        }, onItemMove: { [weak self] oldLocation, newLocation in
            Task { @MainActor in await self?.vaultItemDidMove(from: oldLocation, to: newLocation, root: root) }
        })
        monitor = vaultMonitor
        let pluginStore = VaultStore(root: store.root, filePresenter: vaultMonitor)
        bridge = CommunityPluginVaultBridge(store: pluginStore) { [weak self] in
            // The setting and the vault are read together, as a window changes both at once.
            await MainActor.run {
                let window = self?.workspace
                return Self.deletionMethod(setting: window?.vaultSettings.deletionMethod, windowVault: window?.currentVaultIdentifier,
                                           pluginVault: vaultIdentifier)
            }
        }
        secretStore = CommunityPluginSecretStore(vaultIdentifier: vaultIdentifier)
        let handler = CommunityPluginSchemeHandler(vaultRoot: root)
        schemeHandler = handler
        let configuration = WKWebViewConfiguration()
        // Each vault has its own storage, so a plugin's `localStorage` stays with its vault.
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: vaultIdentifier)
        configuration.setURLSchemeHandler(handler, forURLScheme: CommunityPluginSchemeHandler.scheme)
        configuration.userContentController.addScriptMessageHandler(messageReceiver, contentWorld: .page, name: "graphitePlugins")
        #if canImport(UIKit)
        // The page's own viewport keeps it from zooming (Obsidian mobile's), so a pinch reaches
        // a live view's plugin.
        configuration.ignoresViewportScaleLimits = false
        #endif
        let pluginWebView = WKWebView(frame: .zero, configuration: configuration)
        pluginWebView.navigationDelegate = messageReceiver
        pluginWebView.uiDelegate = messageReceiver // a plugin's alert and confirm, and its file input on the Mac
        #if canImport(UIKit)
        // Apple Pencil and touches reach the page as pointer events (`pointerType` "pen", with
        // `pressure`, `tiltX` and `tiltY`, and hovering as moves without buttons), which
        // Excalidraw draws with. The page never rubber-bands under a stroke that starts
        // outside the plugin's canvas.
        pluginWebView.scrollView.bounces = false
        #endif
        #if DEBUG
        pluginWebView.isInspectable = true
        #endif
        webView = pluginWebView
        departureCountAtPageStart = absence.departureCount
        parkWebViewIfDetached()
        isPageLoaded = false
        pageLoadFailure = nil
        guard let pageAddress = CommunityPluginSchemeHandler.runtimePageAddress else {
            await stopRuntime()
            return
        }
        pluginWebView.load(URLRequest(url: pageAddress))
        await waitForPageLoad()
        // A stop or another vault while waiting leaves this start behind.
        guard webView === pluginWebView else { return }
        guard isPageLoaded else {
            self.workspace?.errorMessage = "Graphite could not start community plugins. " + (pageLoadFailure ?? "")
            await stopRuntime()
            return
        }
        await startRuntime(vaultNamed: root.lastPathComponent, identifier: vaultIdentifier, webView: pluginWebView)
        await loadPluginsThatNoLongerWait(in: pluginWebView, finishingEach: false)
        guard webView === pluginWebView else { return }
        restartLimit.didStart(at: .now)
        _ = try? await send(["operation": "plugins.layoutReady"])
        guard webView === pluginWebView else { return }
        await self.workspace?.restorePluginViews()
        guard webView === pluginWebView else { return }
        await restoreViewsInEveryWindow()
        guard webView === pluginWebView else { return }
        activeDocumentDidChange()
        finishStarting(pluginsTriedInThisRun)
        // Those whose first use came while the others were loading.
        await loadPluginsThatNoLongerWait(in: pluginWebView, finishingEach: true)
        if webView === pluginWebView { isLoadingPlugins = false }
    }

    private func waitForPageLoad() async {
        if isPageLoaded { return }
        await withCheckedContinuation { continuation in pageLoadWaiters.append(continuation) }
    }

    func runtimePageDidLoad(in loadedWebView: WKWebView) {
        guard loadedWebView === webView else { return }
        isPageLoaded = true
        for waiter in pageLoadWaiters { waiter.resume() }
        pageLoadWaiters = []
    }

    /// The runtime's page did not load; the start that waits for it gives up.
    func runtimePageDidFail(in failedWebView: WKWebView, error: Error) {
        guard failedWebView === webView, !isPageLoaded else { return }
        pageLoadFailure = error.localizedDescription
        for waiter in pageLoadWaiters { waiter.resume() }
        pageLoadWaiters = []
    }

    /// WebKit's content process ended (memory pressure, or a plugin that crashes it): everything starts again, unless
    /// it keeps ending.
    func runtimeProcessDidEnd(in endedWebView: WKWebView) {
        guard endedWebView === webView, let workspace, isRuntimeRunning else { return }
        // An end while another app was in front is the system's, for its memory, and no plugin's fault.
        let startsAgain = absence.explainsEnd(ofPageStartedAt: departureCountAtPageStart) || restartLimit.mayStartAgain(afterEndingAt: .now)
        let problem = "The plugin stopped when its web content process ended." + (startsAgain ? " Graphite restarted it." : "")
        for plugin in inventory.plugins where loadStates[plugin.id] == .loaded || loadStates[plugin.id] == .loading { loadStates[plugin.id] = .failed(problem) }
        if !startsAgain { workspace.errorMessage = CommunityPluginRestartLimit.message }
        isStartingPlugins = true
        Task {
            await stopRuntime()
            if startsAgain { await startIfNeeded() }
            isStartingPlugins = false
        }
    }

    /// The vault's plugin secrets the runtime starts with. When the keychain cannot give them
    /// back, the runtime starts without them and the person is told; a plugin's save is then
    /// refused by the store rather than replacing them.
    private func secretsForRuntimeStart() -> [String: String] {
        guard let secretStore else { return [:] }
        guard let secrets = try? secretStore.secrets() else { // The store refuses saves while its item cannot be read.
            showNotice("The keychain did not give back this vault's plugin secrets, so plugins start without them.", pluginIdentifier: nil)
            return [:]
        }
        return secrets
    }

    /// Sends the vault to `startedWebView`'s runtime. A failure is shown only while that runtime still runs: leaving
    /// the vault during a long start (a vault of 40,000 files) removes the page's message handler, and the start then
    /// fails with WebKit's InvalidAccessError, which is no failure of the vault the window now shows.
    /// The vault is named by the caller: the window the start began in may show another one by now.
    private func startRuntime(vaultNamed vaultName: String, identifier vaultIdentifier: UUID, webView startedWebView: WKWebView) async {
        guard let workspace else { return }
        let styles = await vaultStyles()
        let vault: [String: Any] = [
            "name": vaultName,
            "identifier": vaultIdentifier.uuidString,
            "configurationDirectory": ".obsidian",
            "configuration": await applicationConfiguration(),
            "secrets": secretsForRuntimeStart(),
            "appearanceConfiguration": await appearanceConfiguration(),
            // Taken last: a change from here on is told to the page once it has this message (`corePluginsDidChange`).
            "corePlugins": workspace.corePluginDescriptions.map(\.message),
        ]
        var device: [String: Any] = ["resourcePathPrefix": CommunityPluginSchemeHandler.resourcePathPrefix, "isPhone": false]
        #if canImport(UIKit)
        device["isPhone"] = UIDevice.current.userInterfaceIdiom == .phone
        #endif
        do {
            _ = try await send([
                "operation": "runtime.start",
                "vault": vault,
                "device": device,
                "appearance": appearance,
                "compatibleApiVersion": CommunityPluginCompatibility.providedApiVersion,
                "recentFiles": self.workspace?.recentFiles.paths.prefix(50).map(\.rawValue) ?? [],
                "styles": styles,
                "waitingPlugins": try JSONSerialization.jsonObject(with: JSONEncoder().encode(waitingPluginDescriptions())),
            ])
        } catch {
            guard webView === startedWebView, runtimePhase == .running else { return }
            self.workspace?.errorMessage = "Graphite could not start community plugins. " + error.localizedDescription
        }
    }

    /// `.obsidian/app.json` as a JSON object, for `vault.getConfig`.
    func applicationConfiguration() async -> [String: Any] {
        guard let store = workspace?.store, let path = try? VaultPath(".obsidian/app.json"),
              (try? await store.fileExists(path)) == true,
              let snapshot = try? await store.read(path, maximumBytes: 1_048_576),
              let configuration = try? JSONSerialization.jsonObject(with: snapshot.data) as? [String: Any] else { return [:] }
        return configuration
    }

    private func stopRuntime() async {
        guard runtimePhase == .running else { return }
        // What the plugins offered is recorded before they unload and take it back.
        saveStartRecord()
        // Plugins close their views as they unload; the layout keeps those views, so they
        // open again when the plugins do.
        runtimePhase = .stopping(startsAgain: false)
        hasRestoredViews = false
        // Plugins unload in their `onunload`; a plugin that never returns cannot hold up
        // leaving the vault for more than a moment.
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resumption = SingleResumption(continuation)
            Task { _ = try? await send(["operation": "runtime.stop"]); resumption.resume() }
            Task { try? await Task.sleep(for: .seconds(2)); resumption.resume() }
        }
        webView?.configuration.userContentController.removeAllScriptMessageHandlers()
        webView?.stopLoading()
        webView?.removeFromSuperview()
        webView = nil
        schemeHandler = nil
        monitor?.stop()
        monitor = nil
        bridge = nil
        reportedVaultChanges = nil
        vaultChangeTask?.cancel()
        vaultChangeTask = nil
        pendingVaultChanges = []
        editorSnapshots = [:]
        editorSnapshotOrder = []
        isPageLoaded = false
        for waiter in pageLoadWaiters { waiter.resume() }
        pageLoadWaiters = []
        loadedContributions = CommunityPluginContributions()
        isLoadingPlugins = false
        pluginViews = []
        sidebarViewTypesStillOpening = []
        pluginViewsDidChangeInEveryWindow() // The page that ended by itself closed none.
        hasRestoredViews = false
        hasFileMenuItems = false
        hasEditorMenuItems = false
        hasEditorSuggestions = false
        hasEditorChangeListeners = false
        hasPasteListeners = false
        hasDropListeners = false
        hasHoverLinkListeners = false
        liveLinkHovers = CommunityPluginLiveLinkHovers()
        pluginFileExtensions = [:]
        pluginsTakeOverNotes = false
        pluginBasesViews = [:]
        _ = embeddedBasesLeaves.removeAll()
        liveViewIdentifier = nil
        liveViewPictures = [:]
        typingRequest = nil
        lastCodeBlockCopies = [:]
        keptCopyOrder = []
        isPanelPresented = false
        pendingMenu?.finish(choosing: nil)
        pendingMenu = nil
        let startsAgain = runtimePhase == .stopping(startsAgain: true)
        runtimePhase = .stopped
        for (pluginIdentifier, state) in loadStates where state == .loaded || state == .loading { loadStates[pluginIdentifier] = .notStarted }
        if startsAgain {
            isStartingPlugins = true
            await startIfNeeded()
            isStartingPlugins = false
        }
        // A first use the runtime did not live to answer waits no longer; one asked for while it stopped has been started.
        if runtimePhase == .stopped { finishStarting(Set(startingPlugins.keys)) }
    }

    // MARK: Plugins

    /// How long a plugin's `onload` may take before the plugins after it load without waiting.
    @ObservationIgnored var pluginLoadTimeout = Duration.seconds(30)

    private func load(_ plugin: InstalledCommunityPlugin, isEnabledByPerson: Bool) async {
        guard plugin.compatibility.canLoad else {
            loadStates[plugin.id] = .notLoadable(Self.describe(plugin.compatibility))
            logCommunityPlugin(plugin.id, "not loadable", Self.describe(plugin.compatibility))
            return
        }
        guard let store = workspace?.store else { return }
        loadStates[plugin.id] = .loading
        do {
            let package = try await pluginFilesStore(root: store.root).communityPluginPackage(for: plugin)
            var manifest = (try? JSONSerialization.jsonObject(with: plugin.manifest.manifestData) as? [String: Any]) ?? [:]
            manifest["dir"] = plugin.folder.rawValue
            guard isRuntimeRunning else { return }
            guard !staysOffAfterLoading(plugin) else { return }
            let answer = try await send([
                "operation": "plugin.load",
                "manifest": manifest,
                "mainSource": package.mainScript,
                "styles": package.styles,
                "isEnabledByPerson": isEnabledByPerson,
            ], timeout: pluginLoadTimeout)
            // Turned off, or loaded again, while its code ran: what happened since decides the state.
            guard answer["wasUnloadedMeanwhile"] as? Bool != true else { return }
            if staysOffAfterLoading(plugin) {
                _ = try? await send(["operation": "plugin.unload", "pluginIdentifier": plugin.id]) // Stopped meanwhile: nothing left to unload.
            } else if answer["isLoaded"] as? Bool == true {
                loadStates[plugin.id] = .loaded
                logCommunityPlugin(plugin.id, "loaded", plugin.manifest.version)
            } else {
                let problem = answer["errorMessage"] as? String ?? "The plugin did not load."
                loadStates[plugin.id] = .failed(problem)
                logCommunityPlugin(plugin.id, "failed to load", problem)
            }
        } catch CommunityPluginRuntimeError.didNotAnswerInTime {
            // The plugin's `onload` has not settled; the plugins after it load without waiting.
            guard isRuntimeRunning, !staysOffAfterLoading(plugin) else { return }
            let problem = "It did not finish loading in \(Int(pluginLoadTimeout.components.seconds)) seconds, so Graphite went on without it."
            loadStates[plugin.id] = .failed(problem)
            logCommunityPlugin(plugin.id, "failed to load", problem)
        } catch {
            // A runtime stopped meanwhile does not leave failures behind for the next one.
            if isRuntimeRunning, !staysOffAfterLoading(plugin) {
                loadStates[plugin.id] = .failed(error.localizedDescription)
                logCommunityPlugin(plugin.id, "failed to load", error.localizedDescription)
            }
        }
    }

    /// Whether the person turned the plugin off while it loaded, which its state then says.
    private func staysOffAfterLoading(_ plugin: InstalledCommunityPlugin) -> Bool {
        guard !enabledList.isEnabled(plugin.id) else { return false }
        loadStates[plugin.id] = .notStarted
        return true
    }

    /// Turns a plugin on or off in Graphite's list (never Obsidian's), and loads or unloads it.
    func setEnabled(_ plugin: InstalledCommunityPlugin, _ isEnabled: Bool) async {
        guard let store = workspace?.store, let workspace else { return }
        let pluginIdentifier = plugin.id
        do {
            enabledList = try await store.updateCommunityPluginList { @Sendable list in list.setEnabled(pluginIdentifier, isEnabled) }
        } catch {
            workspace.errorMessage.report(error)
            return
        }
        if isEnabled {
            // The plugins are loading one after another, and this one's turn is still to come.
            if isLoadingPlugins, !pluginsTriedInThisRun.contains(pluginIdentifier) { return }
            if runtimePhase == .running {
                pluginsTriedInThisRun.insert(pluginIdentifier)
                await load(plugin, isEnabledByPerson: true)
            } else {
                await startIfNeeded()
            }
        } else {
            await unload(plugin)
        }
    }

    /// Stops a plugin that is turned off now.
    private func unload(_ plugin: InstalledCommunityPlugin) async {
        let pluginIdentifier = plugin.id
        // It takes back all it offers as it unloads; recorded so, it would wait at a later start and nothing would start it.
        startLearning.fingerprints[pluginIdentifier] = nil
        startLearning.fingerprintsOfLoadingPlugins[pluginIdentifier] = nil
        if isRuntimeRunning { _ = try? await send(["operation": "plugin.unload", "pluginIdentifier": pluginIdentifier]) }
        pluginsTriedInThisRun.remove(pluginIdentifier)
        waitingPlugins[pluginIdentifier] = nil
        finishStarting([pluginIdentifier])
        loadStates[pluginIdentifier] = plugin.compatibility.canLoad ? .notStarted : .notLoadable(Self.describe(plugin.compatibility))
        unsupportedFeatures[pluginIdentifier] = nil
        runtimeProblems[pluginIdentifier] = nil
        forgetViewsStillOpening(ofPluginWithIdentifier: pluginIdentifier)
    }

    /// Graphite came back to the front: plugins that another device, or Obsidian, turned on or off meanwhile start or stop
    /// here too. Only then, as none is to come or go under the person's hands.
    func followEnabledListChangedElsewhere() async {
        guard isTurnedOnForVault, !isStartingPlugins, !isLoadingPlugins, !runtimePhase.isStopping, let store = workspace?.store,
              let list = try? await store.communityPluginListIfThere(), // Unreadable, or in no file, as in a sync: not known, so all stays.
              workspace?.store === store else { return }
        // The list may have been read again since, as when the settings page opened, which stops no plugin.
        guard list != enabledList || loadStates.contains(where: { pluginIdentifier, state in state == .loaded && !list.isEnabled(pluginIdentifier) })
        else { return }
        await saveOpenFileViews()
        await reloadInventory()
        // By the list read here too: its file can be gone by the second reading.
        for plugin in inventory.plugins where !list.isEnabled(plugin.id) && !enabledList.isEnabled(plugin.id) {
            switch loadStates[plugin.id] {
            case .loaded?, .failed?: await unload(plugin)
            case .loading?, .notStarted?, .notLoadable?, nil: break
            }
        }
    }

    /// A view that is still opening as its plugin is turned off may never answer, and would be saved with the layout for ever.
    private func forgetViewsStillOpening(ofPluginWithIdentifier pluginIdentifier: String) {
        let viewTypes = CommunityPluginStartRecord.details(of: startLearning.activities[pluginIdentifier] ?? [], after: "registersView:")
        guard !sidebarViewTypesStillOpening.isDisjoint(with: viewTypes) else { return }
        sidebarViewTypesStillOpening.subtract(viewTypes)
        pluginViewsDidChangeInEveryWindow()
    }

    /// Loads every enabled plugin again from disk, as after an update.
    func restartPlugins() async {
        isStartingPlugins = true
        await stopRuntime()
        loadStates = [:]
        unsupportedFeatures = [:]
        runtimeProblems = [:]
        await listAndStartPlugins()
    }

    /// Moves a plugin's folder out of the vault the way the vault deletes files.
    func uninstall(_ plugin: InstalledCommunityPlugin) async {
        guard let workspace, let store = workspace.store else { return }
        if enabledList.isEnabled(plugin.id) { await setEnabled(plugin, false) }
        do {
            _ = try await store.delete(plugin.folder, method: workspace.vaultSettings.deletionMethod)
            loadStates[plugin.id] = nil
            await reloadInventory()
        } catch {
            workspace.errorMessage.report(error)
        }
    }

    // MARK: Commands, ribbon actions and views

    /// Returns the web view to a window's parking place when no panel shows it.
    func parkWebViewIfDetached() {
        CommunityPluginWebViewPlacement.parkIfDetached(webView, in: parkingPlaces.place(preferring: workspace.map { window in ObjectIdentifier(window) }))
        // A live view's tab takes the web view back once the panel or a settings page let it go.
        if liveViewIdentifier != nil {
            Task { @MainActor [weak self] in self?.webViewReleaseCount += 1 }
        }
    }

    /// The panel was closed by the person (a swipe, Done, or leaving a settings page).
    func panelDidClose() {
        isPanelPresented = false
        guard isRuntimeRunning else { return }
        Task { _ = try? await send(["operation": "surface.closed"]) }
    }

    // MARK: The focused document

    /// Tells plugins which file is focused (`file-open`, `getActiveFile`, the active
    /// `MarkdownView`), with the note's text for its editor.
    func activeDocumentDidChange() {
        startForFirstUseIfTheActiveNoteUsesThem()
        guard isRuntimeRunning else { return }
        let description = activeDocumentDescription(includingEditor: true)
        Task { _ = try? await send(["operation": "workspace.activeDocument", "activeDocument": description, "recentFiles": workspace?.recentFiles.paths.prefix(50).map(\.rawValue) ?? []]) }
    }

    func appearanceDidChange(isDark: Bool) {
        appearance = isDark ? "dark" : "light"
        guard isRuntimeRunning else { return }
        Task { _ = try? await send(["operation": "appearance.changed", "appearance": appearance]) }
    }

    func activeDocumentDescription(includingEditor: Bool, sendsOnlyChange: Bool = false) -> Any {
        guard let workspace, let path = workspace.selection else { return NSNull() }
        guard let session = workspace.markdownSession, session.path == path else { return ["path": path.rawValue, "mode": "file"] }
        var description: [String: Any] = ["path": path.rawValue, "mode": session.viewMode == .reading ? "reading" : (session.viewMode == .source ? "source" : "livePreview")]
        if includingEditor { description["editorSnapshot"] = editorSnapshot(of: session, sendsOnlyChange: sendsOnlyChange) }
        return description
    }

    // MARK: Vault changes

    /// Tells the plugins what changed 300 ms after the first report. A later report joins those waiting and does not
    /// start the wait again: during a sync, which pauses for no longer than that, the plugins would hear of nothing.
    func vaultItemsDidChange(_ changedLocations: Set<URL>, root: URL) {
        pendingVaultChanges.formUnion(changedLocations)
        guard vaultChangeTask == nil, !pendingVaultChanges.isEmpty else { return }
        vaultChangeTask = Task {
            try? await Task.sleep(for: .milliseconds(300)) // Cancelled: the plugins stopped, which the guard finds.
            guard !Task.isCancelled else { return }
            vaultChangeTask = nil
            let changedLocations = pendingVaultChanges
            pendingVaultChanges = []
            // Finding where thousands of reported files are touches the disk for each folder of each path.
            let changes = await Task.detached(priority: .utility) { Self.changesPluginsHearOf(changedLocations, root: root) }.value
            guard isRuntimeRunning, !changes.isEmpty else { return }
            _ = try? await send(["operation": "vault.changes", "changes": changes.map(\.message)]) // Plugins that stopped meanwhile hear nothing.
            if changes.contains(where: { change in change.path == ".obsidian/app.json" }) { await sendVaultConfiguration() }
        }
    }

    // MARK: Talking to the runtime

    /// Sends a message, giving up after `timeout`: a plugin that never answers (a loop that
    /// does not end, a promise never kept) leaves the person waiting no longer than that.
    /// - Parameter takeLateAnswer: Given the answer when it comes after all; an empty one when it is a failure.
    @discardableResult
    func send(_ message: [String: Any], timeout: Duration, takeLateAnswer: (([String: Any]) -> Void)? = nil) async throws -> [String: Any] {
        let firstOutcome = FirstOutcome()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            firstOutcome.continuation = continuation
            Task {
                do {
                    let answer = try await send(message)
                    if firstOutcome.outcome == nil { firstOutcome.finish(with: .success(answer)) } else { takeLateAnswer?(answer) }
                } catch {
                    if firstOutcome.outcome == nil { firstOutcome.finish(with: .failure(error)) } else { takeLateAnswer?([:]) }
                }
            }
            Task {
                try? await Task.sleep(for: timeout)
                firstOutcome.finish(with: .failure(CommunityPluginRuntimeError.didNotAnswerInTime))
            }
        }
        guard let outcome = firstOutcome.outcome else { throw GraphiteError.unavailable("Community plugins did not answer.") }
        return try outcome.get()
    }

    /// Sends a message to the runtime and returns its answer; a failure it reports throws.
    @discardableResult
    func send(_ message: [String: Any]) async throws -> [String: Any] {
        guard let webView else { throw GraphiteError.unavailable("Community plugins are not running.") }
        let answer = try await webView.callAsyncJavaScript("return await GraphitePluginRuntime.receive(message);", arguments: ["message": message], in: nil, contentWorld: .page)
        let dictionary = answer as? [String: Any] ?? [:]
        if let failure = dictionary["failure"] as? [String: Any] {
            throw GraphiteError.unavailable(failure["message"] as? String ?? "The plugin runtime failed.")
        }
        return dictionary
    }

    /// Answers a message from the runtime.
    func answer(_ body: Any) async -> Any {
        guard let message = body as? [String: Any], let operation = message["operation"] as? String else {
            return Self.failure("invalidData", "Graphite could not read the plugin runtime's message.")
        }
        // A message WebKit made from a plugin's values can hold dates or infinite numbers,
        // which JSON cannot; JSONSerialization would raise an exception nothing catches.
        guard JSONSerialization.isValidJSONObject(message) else {
            return Self.failure("invalidData", "The plugin sent a value Graphite cannot read, such as a date object.")
        }
        if CommunityPluginVaultBridge.handles(operation) {
            guard let bridge, let messageData = try? JSONSerialization.data(withJSONObject: message) else { return Self.failure("unavailable", "Community plugins are not running.") }
            let path = (message["path"] as? String).flatMap { path in try? VaultPath(path) } // The operation refuses a path that is none.
            if let path, message["isChangingInPlace"] as? Bool == true, await !prepareOpenNote(at: path, for: operation) {
                return Self.failure("conflict", "“\(path.name)” has text typed since the plugin read it.")
            }
            let answerData = await bridge.respond(to: messageData)
            if let path { await showWrittenFileInItsTab(at: path, after: operation) }
            // Answered as JSON text, which the runtime parses in WebKit's process: a note or a
            // listing of the vault is not decoded on the app's main thread.
            return String(decoding: answerData, as: UTF8.self)
        }
        return await answerHostOperation(operation, message)
    }

    private func answerHostOperation(_ operation: String, _ message: [String: Any]) async -> Any {
        switch operation {
        case "editor.apply":
            return await applyEditorChange(message)
        case "network.request":
            guard let messageData = try? JSONSerialization.data(withJSONObject: message),
                  let request = try? JSONDecoder().decode(CommunityPluginNetworkRequest.self, from: messageData) else { return Self.failure("invalidData", "The plugin's request could not be read.") }
            do { return try await request.perform().jsonObject } catch { return Self.failure("network", error.localizedDescription) }
        case "markdown.render":
            // Parsed off the main thread: the reading view asks for every section of a note
            // while plugins change how notes read.
            let markdown = message["markdown"] as? String ?? ""
            let rendering = await Task.detached(priority: .userInitiated) { () -> Result<String, any Error> in
                Result { try CommunityPluginMarkdownRendering.html(for: markdown) }
            }.value
            switch rendering {
            case .success(let html): return ["html": html]
            case .failure(let error): return Self.failure("tooLarge", error.localizedDescription)
            }
        // Both answer with the document then focused, so a plugin that opens a note and goes
        // on in its editor (Advanced URI puts the cursor at its end) has that note's editor
        // at once, not the one open before.
        case "workspace.openFile":
            guard let pathText = message["path"] as? String, let path = try? VaultPath(pathText) else { return Self.failure("invalidPath", "The plugin named no file to open.") }
            await workspace?.open(path, placement: message["placement"] as? String == "newTab" ? .newTab : .currentTab)
            return ["activeDocument": activeDocumentDescription(includingEditor: true)] as [String: Any]
        case "workspace.openLinkText":
            guard let workspace, let linktext = message["linktext"] as? String else { return Self.failure("invalidData", "The plugin named no link to open.") }
            let source = (message["sourcePath"] as? String).flatMap { sourcePath in try? VaultPath(sourcePath) } ?? workspace.selection ?? .root
            // A path that holds a `#` comes escaped, as a Markdown link's.
            await workspace.follow(linktext, from: source, isWiki: message["isMarkdownLink"] as? Bool != true,
                                   placement: message["placement"] as? String == "newTab" ? .newTab : .currentTab)
            return ["activeDocument": activeDocumentDescription(includingEditor: true)] as [String: Any]
        case "workspace.renameFile":
            return await renameFileUpdatingLinks(message)
        case "clipboard.readText":
            // WebKit refuses the hidden plugins' page the clipboard; plugins read it through
            // Graphite when they act on the person's command (ReadItLater, Linter's paste).
            return ["text": Pasteboard.text ?? ""] as [String: Any]
        case "clipboard.writeText":
            Pasteboard.copy(message["text"] as? String ?? "")
            return [:] as [String: Any]
        case "menu.show":
            let chosenPosition: Any = await showMenu(message["items"] as? [[String: Any]] ?? []) ?? NSNull()
            return ["chosenPosition": chosenPosition] as [String: Any]
        default:
            receiveNotification(operation, message)
            return [:] as [String: Any]
        }
    }

    /// How long a plugin's rename waits while no "Update links?" question names the file and
    /// no answered move of it runs: the moment before an answer's move starts (the dialog
    /// closes before its button's action runs), or a question dismissed without an answer.
    @ObservationIgnored var renameAnswerDeadline = Duration.seconds(10)

    private func receiveNotification(_ operation: String, _ message: [String: Any]) {
        let pluginIdentifier = message["pluginIdentifier"] as? String
        switch operation {
        case "commands.changed":
            loadedContributions.commands = (message["commands"] as? [[String: Any]] ?? []).compactMap { command in
                guard let identifier = command["commandIdentifier"] as? String, let name = command["name"] as? String else { return nil }
                let hotkeys = (command["hotkeys"] as? [NSDictionary] ?? []).compactMap { hotkey in
                    KeyCombination(obsidianModifiers: hotkey["modifiers"] as? [String] ?? [], key: hotkey["key"] as? String ?? "")
                }
                return CommunityPluginCommand(id: identifier, name: name, needsEditor: command["needsEditor"] as? Bool == true,
                                              pluginIdentifier: command["pluginIdentifier"] as? String, defaultCombinations: hotkeys)
            }
        case "ribbon.changed":
            loadedContributions.ribbonActions = (message["items"] as? [[String: Any]] ?? []).compactMap { item in
                guard let identifier = item["ribbonIdentifier"] as? String, let owner = item["pluginIdentifier"] as? String else { return nil }
                return CommunityPluginRibbonAction(id: identifier, pluginIdentifier: owner, title: item["title"] as? String ?? "")
            }
        case "views.changed":
            pluginViews = (message["views"] as? [[String: Any]] ?? []).compactMap { view in
                guard let identifier = view["leafIdentifier"] as? String else { return nil }
                return CommunityPluginView(id: identifier, title: view["title"] as? String ?? "", viewType: view["viewType"] as? String ?? "",
                                           icon: view["icon"] as? String ?? "", placement: CommunityPluginView.Placement(rawValue: view["placement"] as? String ?? "") ?? .tab,
                                           isLive: view["isLive"] as? Bool == true, filePath: view["filePath"] as? String, state: view["state"] as? String)
            }
            pluginViewsDidChangeInEveryWindow()
            let awaiting = revealsAwaitingTheirView.filter { reveal in pluginView(withIdentifier: reveal.identifier) != nil }
            revealsAwaitingTheirView.removeAll { reveal in awaiting.contains { $0.identifier == reveal.identifier } }
            for reveal in awaiting { revealView(reveal.identifier, replacesCurrentTab: reveal.replacesCurrentTab) }
        case "view.reveal":
            guard let identifier = message["leafIdentifier"] as? String else { return }
            let replacesCurrentTab = message["replacesCurrentTab"] as? Bool == true
            // A view is not shown before the list that names it has arrived, and is not dropped either: it
            // waits for the list.
            guard pluginView(withIdentifier: identifier) != nil else {
                revealsAwaitingTheirView.append((identifier, replacesCurrentTab))
                if revealsAwaitingTheirView.count > Self.maximumRevealsAwaitingTheirView { revealsAwaitingTheirView.removeFirst() }
                return
            }
            revealView(identifier, replacesCurrentTab: replacesCurrentTab)
        case "codeBlocks.changed":
            loadedContributions.codeBlockLanguageOwners = message["owners"] as? [String: String] ?? [:]
        case "editor.listenersChanged":
            hasEditorSuggestions = message["hasEditorSuggestions"] as? Bool == true
            hasEditorChangeListeners = message["hasEditorChangeListeners"] as? Bool == true
            hasPasteListeners = message["hasPasteListeners"] as? Bool == true
            hasDropListeners = message["hasDropListeners"] as? Bool == true
            hasHoverLinkListeners = message["hasHoverLinkListeners"] as? Bool == true
        case "hoverLink.show":
            showLinkHoveredInLiveView(CommunityPluginRuntimeMessage.decoded(CommunityPluginLiveLinkHover.self, from: message))
        case "hoverLink.end":
            endLinkHoverInLiveView(numbered: message["hoverNumber"] as? Int)
        case "fileViews.changed":
            let extensions = message["extensions"] as? [String: String] ?? [:]
            if extensions != pluginFileExtensions { pluginFileExtensions = extensions }
            let takesOverNotes = message["takesOverNotes"] as? Bool == true
            if takesOverNotes != pluginsTakeOverNotes { pluginsTakeOverNotes = takesOverNotes }
        case "basesViews.changed":
            if let viewTypes = CommunityPluginRuntimeMessage.decoded(CommunityPluginBasesViewTypes.self, from: message) { receive(viewTypes) }
        case "basesView.setOption":
            if let save = CommunityPluginRuntimeMessage.decoded(CommunityPluginBasesViewOptionSave.self, from: message) { saveBasesViewOption(save) }
        case "menus.changed":
            hasFileMenuItems = message["hasFileMenuItems"] as? Bool == true
            hasEditorMenuItems = message["hasEditorMenuItems"] as? Bool == true
        case "postProcessors.changed":
            loadedContributions.postProcessingPluginIdentifiers = message["pluginIdentifiers"] as? [String] ?? []
        case "styles.changed":
            updatePluginStyleSheets(message["styles"] as? String ?? pluginStyleSheets)
            let bodyClasses = message["bodyClasses"] as? String ?? "", bodyStyle = message["bodyStyle"] as? String ?? ""
            if bodyClasses != pluginBodyClasses { pluginBodyClasses = bodyClasses }
            if bodyStyle != pluginBodyStyle { pluginBodyStyle = bodyStyle }
        case "appearance.setConfig":
            guard let key = message["key"] as? String else { return }
            applyAppearanceSetting(key, value: message["value"])
        case "codeBlock.changed":
            guard let blockIdentifier = message["blockIdentifier"] as? String, let html = message["html"] as? String else { return }
            shownCodeBlocks[blockIdentifier]?.receive(html: html, copyNumber: message["copyNumber"] as? Int)
        case "workspace.openExternalLink":
            guard let addressText = message["address"] as? String, let address = URL(string: addressText),
                  let scheme = address.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return }
            ExternalLinkOpener.open(address)
        case "plugin.settingTabChanged":
            if let pluginIdentifier {
                if message["hasSettingTab"] as? Bool == true { loadedContributions.pluginsWithSettings.insert(pluginIdentifier) }
                else { loadedContributions.pluginsWithSettings.remove(pluginIdentifier) }
            }
        case "plugin.activity":
            if let pluginIdentifier, let activity = message["activity"] as? String { pluginDid(activity, pluginIdentifier: pluginIdentifier) }
        case "plugin.unsupportedFeature":
            guard let featureName = message["featureName"] as? String else { return }
            let owner = pluginIdentifier ?? "unknown"
            if !(unsupportedFeatures[owner] ?? []).contains(featureName) {
                unsupportedFeatures[owner, default: []].append(featureName)
                logCommunityPlugin(owner, "unsupported", featureName)
            }
        case "plugin.failure":
            guard let problem = message["message"] as? String else { return }
            let owner = pluginIdentifier ?? "unknown"
            logCommunityPlugin(owner, "failure", problem)
            runtimeProblems[owner, default: []].append(problem)
            if (runtimeProblems[owner]?.count ?? 0) > 5 { runtimeProblems[owner]?.removeFirst() }
        case "plugin.writeConflict":
            let pluginName = pluginIdentifier.flatMap(pluginName(of:)) ?? "A plugin"
            showNotice("\(pluginName) did not overwrite “\(message["path"] as? String ?? "")”: the file changed after it read it.", pluginIdentifier: pluginIdentifier)
        case "notice.show":
            guard let noticeIdentifier = message["noticeIdentifier"] as? String else { return }
            let notice = CommunityPluginNotice(id: noticeIdentifier, message: message["message"] as? String ?? "", pluginName: pluginIdentifier.flatMap(pluginName(of:)),
                                               actions: (message["actions"] as? [String] ?? []).prefix(3).map { title in title })
            notices.append(notice)
            if notices.count > 4 { notices.removeFirst() }
            let duration = message["durationMilliseconds"] as? Int ?? 4500
            if duration > 0 { scheduleNoticeRemoval(noticeIdentifier, afterMilliseconds: duration) }
        case "notice.update":
            if let noticeIdentifier = message["noticeIdentifier"] as? String, let position = notices.firstIndex(where: { notice in notice.id == noticeIdentifier }) {
                notices[position].message = message["message"] as? String ?? ""
            }
        case "notice.hide":
            notices.removeAll { notice in notice.id == message["noticeIdentifier"] as? String }
        case "surface.present":
            presentPanel(title: message["title"] as? String ?? "", isDialog: message["isDialog"] as? Bool ?? true)
        case "surface.dismiss":
            if !isPanelShownInline { isPanelPresented = false }
        case "settings.open":
            requestSettings(of: message["pluginIdentifier"] as? String ?? "")
        case "plugins.setEnabled":
            guard let identifier = message["pluginIdentifier"] as? String, let plugin = inventory.plugins.first(where: { plugin in plugin.id == identifier }) else { return }
            let isEnabled = message["isEnabled"] as? Bool == true
            Task { await setEnabled(plugin, isEnabled) }
        case "secrets.set":
            guard let secretIdentifier = message["secretIdentifier"] as? String else { return }
            do { try secretStore?.setSecret(message["secret"] as? String ?? "", forIdentifier: secretIdentifier) }
            catch { showNotice(error.localizedDescription, pluginIdentifier: pluginIdentifier) }
        default:
            break
        }
        if CommunityPluginStartRecord.changingNotifications.contains(operation) { startRecordDidChange() }
    }

    private func receive(_ viewTypes: CommunityPluginBasesViewTypes) {
        let registrations = Dictionary(viewTypes.views.map { registration in (registration.viewType, registration) }, uniquingKeysWith: { _, last in last })
        guard registrations != pluginBasesViews else { return }
        pluginBasesViews = registrations
        // Leaves kept for embeds run the plugin's old code once it reloads.
        for leafIdentifier in embeddedBasesLeaves.removeAll() { closeView(leafIdentifier) }
    }

    func updatePluginStyleSheets(_ styles: String) {
        if styles != pluginStyleSheets { pluginStyleSheets = styles }
    }

    // MARK: Plugins' links and names

    /// Hands a link's action to the plugin that registered it (`registerObsidianProtocolHandler`),
    /// starting that plugin first when it waits for its first use; false when no plugin took it.
    func openPluginLink(action: String, parameters: [String: String]) async -> Bool {
        await startForFirstUse(of: waitingPlugins(openingLinksWith: action))
        if runtimePhase != .running { await startIfNeeded() }
        guard runtimePhase == .running else { return false }
        let answer = try? await send(["operation": "protocol.open", "action": action, "parameters": parameters], timeout: .seconds(10))
        return answer?["isHandled"] as? Bool == true
    }

    func pluginName(of pluginIdentifier: String) -> String? {
        inventory.plugins.first { plugin in plugin.id == pluginIdentifier }?.manifest.name
    }

    static func failure(_ kind: String, _ message: String) -> [String: Any] {
        ["failure": ["kind": kind, "message": message]]
    }
}
