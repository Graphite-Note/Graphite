import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// What `CommunityPluginHost` does, in which order, when it starts the plugins of a vault:
/// the page loads, the runtime starts with the vault's files, each enabled plugin loads in
/// name order, the layout is ready, the saved views open, and the focused note is announced.
@MainActor
final class CommunityPluginHostStartSequenceTests: XCTestCase {
    private let testBed = CommunityPluginHostTestBed()

    override func tearDown() async throws {
        await testBed.tearDown()
    }

    private static func recordingPluginSource(opensView: Bool) -> String {
        """
        'use strict';
        const { Plugin, ItemView } = require('obsidian');
        class RecordedView extends ItemView {
            getViewType() { return 'recorded-view'; }
            getDisplayText() { return 'Recorded'; }
            getIcon() { return 'clock'; }
            async onOpen() { window.startSequence.push('view.onOpen'); }
        }
        module.exports = class RecordingPlugin extends Plugin {
            async onload() {
                window.startSequence = window.startSequence || [];
                const identifier = this.manifest.id;
                window.startSequence.push('plugin.load:' + identifier + ':files=' + this.app.vault.getFiles().length + ':layoutReady=' + this.app.workspace.layoutReady);
                this.app.workspace.onLayoutReady(() => window.startSequence.push('layoutReady:' + identifier));
                this.registerEvent(this.app.workspace.on('file-open', (file) => window.startSequence.push('file-open:' + identifier + ':' + (file ? file.path : 'none'))));
                if (\(opensView ? "true" : "false")) {
                    this.registerView('recorded-view', (leaf) => new RecordedView(leaf));
                    this.addCommand({ id: 'open-side-view', name: 'Open side view', callback: async () => {
                        await this.app.workspace.getRightLeaf(false).setViewState({ type: 'recorded-view', active: true });
                    } });
                }
            }
        };
        """
    }

    func testPluginsLoadInNameOrderAfterTheVaultIsReadAndTheLayoutIsReadyBeforeTheViewsAndTheNoteAreAnnounced() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([
            ("b-recorder", Self.recordingPluginSource(opensView: false)),
            ("a-recorder", Self.recordingPluginSource(opensView: true)),
        ])
        let host = workspace.communityPlugins
        await workspace.open(try VaultPath("Note.md"))
        try await testBed.runCommand("open-side-view", of: "a-recorder", in: workspace)
        try await waitUntil("Graphite keeps what opens the sidebar view again") { workspace.restorableSidebarPluginViews.views.contains { view in view.viewType == "recorded-view" } }

        await host.restartPlugins()

        let expectedSequence = [
            "plugin.load:a-recorder:files=1:layoutReady=false",
            "plugin.load:b-recorder:files=1:layoutReady=false",
            "layoutReady:a-recorder",
            "layoutReady:b-recorder",
            "view.onOpen",
            "file-open:a-recorder:Note.md",
            "file-open:b-recorder:Note.md",
        ]
        var sequence: [String] = []
        let deadline = Date.now.addingTimeInterval(20)
        while sequence != expectedSequence, Date.now < deadline {
            sequence = try await testBed.evaluate("return window.startSequence;", in: host) as? [String] ?? []
            await Task.yield()
        }
        XCTAssertEqual(sequence, expectedSequence)
        XCTAssertTrue(host.hasRestoredViews)
    }

    /// A view in a tab of the window behind stayed dead after a restart, and so did every tab's once the page had ended
    /// by itself, when nothing closes the views (HUNT-758).
    /// The views of a window that then closed went on running, seen nowhere (HUNT-820).
    func testEveryWindowsPluginViewsOpenAgainAfterThePageEndedAndCloseWithTheirWindow() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("a-recorder", Self.recordingPluginSource(opensView: true))])
        let host = workspace.communityPlugins
        let secondWindow = WorkspaceModel(processServices: workspace.processServices, clock: LiveApplicationClock())
        try await secondWindow.openFolderAsVault(try XCTUnwrap(workspace.folderAccess).root)
        XCTAssertIdentical(secondWindow.communityPlugins, host)
        for window in [workspace, secondWindow] {
            window.openNewTab()
            window.document(for: window.layout.activeTab.id).restorablePluginView = SavedTabLayout.PluginView(viewType: "recorded-view", state: "{}")
            await window.restorePluginViewsInTabs()
        }
        func viewIdentifier(in window: WorkspaceModel) -> String? { window.tabDocuments.values.compactMap(\.pluginViewIdentifier).first }
        let endedIdentifiers = [workspace, secondWindow].map { window in viewIdentifier(in: window) }
        XCTAssertFalse(endedIdentifiers.contains(nil))

        host.runtimeProcessDidEnd(in: try XCTUnwrap(host.webView))

        try await waitUntil("both windows show the view again", timeoutSeconds: 30) {
            [workspace, secondWindow].allSatisfy { window in
                guard let identifier = viewIdentifier(in: window) else { return false }
                return !endedIdentifiers.contains(identifier) && host.pluginView(withIdentifier: identifier) != nil
            }
        }

        let keptIdentifier = try XCTUnwrap(viewIdentifier(in: workspace)), closedIdentifier = try XCTUnwrap(viewIdentifier(in: secondWindow))
        secondWindow.windowDidClose()
        try await waitUntil("the closed window's view closes") { host.pluginView(withIdentifier: closedIdentifier) == nil }
        XCTAssertNotNil(host.pluginView(withIdentifier: keptIdentifier))
        XCTAssertEqual(viewIdentifier(in: workspace), keptIdentifier)
    }

    /// Plugins went on with the note of the window before, and deleted files as the vault of the window they started in
    /// says, or into the Trash once that window had closed (HUNT-914, HUNT-915).
    func testPluginsFollowTheNoteAndTheDeletionSettingOfTheWindowInFront() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("a-recorder", Self.recordingPluginSource(opensView: false))],
                                                                      files: ["First.md": "First.\n", "Second.md": "Second.\n", "Old.md": "Old.\n"])
        let host = workspace.communityPlugins
        let secondWindow = WorkspaceModel(processServices: workspace.processServices, clock: LiveApplicationClock())
        let vault = try XCTUnwrap(workspace.folderAccess).root
        try await secondWindow.openFolderAsVault(vault)
        await workspace.open(try VaultPath("First.md"))
        await secondWindow.open(try VaultPath("Second.md"))
        func lastOpenedFile() async -> String? {
            // Not there yet: asked again.
            let sequence = try? await testBed.evaluate("return window.startSequence.filter((entry) => entry.startsWith('file-open'));", in: host)
            return (sequence as? [String])?.last
        }

        workspace.windowCameToFront()
        try await waitUntil("the first window's note") { await lastOpenedFile() == "file-open:a-recorder:First.md" }
        secondWindow.windowCameToFront()
        try await waitUntil("the second window's note") { await lastOpenedFile() == "file-open:a-recorder:Second.md" }

        workspace.vaultSettings.deletionMethod = .permanent
        secondWindow.vaultSettings.deletionMethod = .vaultTrash
        _ = try await testBed.evaluate("await app.fileManager.trashFile(app.vault.getFileByPath('Old.md'));", in: host)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent(".trash/Old.md").path))
        let secondWindowsTabs = secondWindow.layout.saved
        secondWindow.windowDidClose()
        try await waitUntil("the plugins act on the window left") { host.workspace === workspace }
        try await waitUntil("its note again") { await lastOpenedFile() == "file-open:a-recorder:First.md" }

        // A window that opens with its note in front comes to the front before the plugins are its own.
        let restoredWindow = WorkspaceModel(processServices: workspace.processServices, clock: LiveApplicationClock())
        await restoredWindow.openVaultOfWindow(try XCTUnwrap(workspace.currentVaultIdentifier), tabs: .window(secondWindowsTabs), showing: nil)
        XCTAssertIdentical(host.workspace, restoredWindow)
        try await waitUntil("the restored window's note") { await lastOpenedFile() == "file-open:a-recorder:Second.md" }
    }

    /// A window that has gone on to another vault, or closed, does not say how the plugins' files are deleted (HUNT-915).
    func testAPluginDeletesForGoodOnlyAsItsOwnVaultSays() {
        let pluginVault = UUID()
        for setting in DeletionMethod.allCases {
            XCTAssertEqual(CommunityPluginHost.deletionMethod(setting: setting, windowVault: pluginVault, pluginVault: pluginVault), setting)
            XCTAssertEqual(CommunityPluginHost.deletionMethod(setting: setting, windowVault: UUID(), pluginVault: pluginVault), .systemTrash, "Another vault.")
            XCTAssertEqual(CommunityPluginHost.deletionMethod(setting: setting, windowVault: nil, pluginVault: pluginVault), .systemTrash, "No vault.")
        }
        XCTAssertEqual(CommunityPluginHost.deletionMethod(setting: nil, windowVault: nil, pluginVault: pluginVault), .systemTrash, "No window.")
        XCTAssertEqual(ObsidianSettings().deletionMethod, .systemTrash, "What a window has until the vault's setting is read.")
    }

    /// A view that is open only once a test calls what it left in `window.openings`.
    private static let slowViewPluginSource = """
        'use strict';
        const { Plugin, ItemView } = require('obsidian');
        class SlowView extends ItemView {
            getViewType() { return 'slow-view'; }
            getDisplayText() { return 'Slow'; }
            async onOpen() {
                window.openings = window.openings || [];
                await new Promise((resolve) => window.openings.push(resolve));
            }
            async onClose() { window.closedCount = (window.closedCount || 0) + 1; }
        }
        module.exports = class SlowViewPlugin extends Plugin {
            onload() { this.registerView('slow-view', (leaf) => new SlowView(leaf)); }
        };
        """

    /// A view still opening as its window closed stayed open, seen nowhere (HUNT-820).
    func testAPluginViewThatOpensAfterItsWindowClosedClosesToo() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("slow-view-plugin", Self.slowViewPluginSource)])
        let host = workspace.communityPlugins
        let secondWindow = WorkspaceModel(processServices: workspace.processServices, clock: LiveApplicationClock())
        try await secondWindow.openFolderAsVault(try XCTUnwrap(workspace.folderAccess).root)
        secondWindow.openNewTab()
        let document = secondWindow.document(for: secondWindow.layout.activeTab.id)
        document.restorablePluginView = SavedTabLayout.PluginView(viewType: "slow-view", state: "{}")
        let restoring = Task { await secondWindow.restorePluginViewsInTabs() }
        try await waitUntil("the view is opening", timeoutSeconds: 8) {
            (try? await self.testBed.evaluate("return (window.openings || []).length > 0;", in: host)) as? Bool == true
        }

        secondWindow.windowDidClose()
        try await waitUntil("the window leaves the vault") { !host.windowsOnVault.contains(secondWindow) }
        _ = try await testBed.evaluate("for (const finish of window.openings) finish(); return true;", in: host)
        await restoring.value

        XCTAssertNil(document.pluginViewIdentifier)
        XCTAssertNotNil(document.restorablePluginView, "It opens again with the window.")
        try await waitUntil("the view closes") {
            (try? await self.testBed.evaluate("return window.closedCount === window.openings.length;", in: host)) as? Bool == true
        }
    }

    /// A view that took longer to open than the others wait for lost its saved place, and stayed open, seen nowhere (HUNT-901).
    func testAPluginViewThatOpensLateKeepsItsPlaceAndShowsInItsTab() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("slow-view-plugin", Self.slowViewPluginSource)])
        let host = workspace.communityPlugins
        host.viewRestoreTimeout = .milliseconds(200)
        workspace.openNewTab()
        let document = workspace.document(for: workspace.layout.activeTab.id)
        document.restorablePluginView = SavedTabLayout.PluginView(viewType: "slow-view", state: "{}")

        await workspace.restorePluginViewsInTabs()
        XCTAssertNil(document.pluginViewIdentifier)
        XCTAssertNotNil(document.restorablePluginView, "It opens again should Graphite quit now.")
        try await waitUntil("the view is opening", timeoutSeconds: 8) {
            (try? await self.testBed.evaluate("return (window.openings || []).length > 0;", in: host)) as? Bool == true
        }
        await workspace.restorePluginViewsInTabs()
        let openingCount = try await testBed.evaluate("const count = window.openings.length; for (const finish of window.openings) finish(); return count;", in: host)
        XCTAssertEqual(openingCount as? Int, 1, "The view still opening is not opened a second time.")

        try await waitUntil("the tab shows the view") {
            document.pluginViewIdentifier.flatMap { identifier in host.pluginView(withIdentifier: identifier) } != nil
        }
    }

    /// A sidebar view still opening as Graphite quit was gone from the saved layout (HUNT-919).
    func testASidebarViewStillOpeningStaysSaved() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("slow-view-plugin", Self.slowViewPluginSource)])
        let host = workspace.communityPlugins
        try await waitUntil("the plugins have started", timeoutSeconds: 30) { host.hasRestoredViews }
        host.viewRestoreTimeout = .milliseconds(200)
        let savedView = SavedTabLayout.PluginView(viewType: "slow-view", state: "{\"page\":4}")
        workspace.restorableSidebarPluginViews = ([savedView], "slow-view")

        await workspace.restorePluginViews()
        XCTAssertEqual(workspace.savedLayoutWithPluginViews().sidebarPluginViews, [savedView])
        try await waitUntil("the view is opening", timeoutSeconds: 8) {
            (try? await self.testBed.evaluate("return (window.openings || []).length > 0;", in: host)) as? Bool == true
        }
        workspace.pluginViewsDidChange()
        XCTAssertEqual(workspace.savedLayoutWithPluginViews().sidebarPluginViews, [savedView], "Another view's change leaves it alone.")
        await workspace.restorePluginViews()
        let openingCount = try await testBed.evaluate("const count = window.openings.length; for (const finish of window.openings) finish(); return count;", in: host)
        XCTAssertEqual(openingCount as? Int, 1, "The view still opening is not opened a second time.")

        try await waitUntil("the sidebar has the view") {
            host.sidebarViewTypesStillOpening.isEmpty && host.sidebarViews.contains { view in view.viewType == "slow-view" }
        }
        XCTAssertEqual(workspace.savedLayoutWithPluginViews().sidebarPluginViews?.map(\.viewType), ["slow-view"])
    }

    /// Turned off while its view was still opening, a plugin left the view in the saved layout for ever (HUNT-919).
    func testAViewStillOpeningIsNotSavedOnceItsPluginIsOff() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("slow-view-plugin", Self.slowViewPluginSource)])
        let host = workspace.communityPlugins
        try await waitUntil("the plugins have started", timeoutSeconds: 30) { host.hasRestoredViews }
        host.viewRestoreTimeout = .milliseconds(200)
        workspace.restorableSidebarPluginViews = ([SavedTabLayout.PluginView(viewType: "slow-view", state: "{}")], "slow-view")
        await workspace.restorePluginViews()
        XCTAssertEqual(host.sidebarViewTypesStillOpening, ["slow-view"])

        let plugin = try XCTUnwrap(host.inventory.plugins.first { plugin in plugin.id == "slow-view-plugin" })
        await host.setEnabled(plugin, false)

        XCTAssertEqual(host.sidebarViewTypesStillOpening, [])
        try await waitUntil("the layout is without the view") { workspace.savedLayoutWithPluginViews().sidebarPluginViews?.isEmpty ?? true }
    }

    /// Plugins that a window started got the name and the identifier of the vault that window had gone on to (HUNT-916).
    func testPluginsKeepTheirVaultWhenTheWindowThatStartedThemOpensAnother() async throws {
        let workspace = try await testBed.workspaceWithPlugins([("a-recorder", Self.recordingPluginSource(opensView: false))])
        let host = workspace.communityPlugins
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let vaultName = try XCTUnwrap(workspace.folderAccess).root.lastPathComponent
        let otherVault = try testBed.makeVault(plugins: [])
        let startingWindow = WorkspaceModel(processServices: workspace.processServices, clock: LiveApplicationClock())
        try await startingWindow.openFolderAsVault(try XCTUnwrap(workspace.folderAccess).root)
        XCTAssertIdentical(host.workspace, startingWindow)

        let start = Task { await host.setTurnedOnForVault(true) }
        // The page tells Graphite that it has loaded through its delegate: the test does so once the window has moved on.
        try await waitUntil("the page is made") {
            host.webView?.navigationDelegate = nil
            return host.webView != nil
        }
        let webView = try XCTUnwrap(host.webView)
        try await startingWindow.openFolderAsVault(otherVault)
        XCTAssertIdentical(host.workspace, workspace)
        try await waitUntil("the page is ready", timeoutSeconds: 30) {
            // Not there yet: asked again.
            let isReady = try? await self.testBed.evaluate("return typeof GraphitePluginRuntime === 'object' && document.readyState === 'complete';", in: host)
            return isReady as? Bool == true
        }
        host.runtimePageDidLoad(in: webView)
        await start.value
        try await waitUntil("the plugin loads", timeoutSeconds: 30) { host.loadStates["a-recorder"] == .loaded }

        let named = try await testBed.evaluate("const app = GraphitePluginRuntime.app; return [app.vault.getName(), app.appId];", in: host) as? [String]
        XCTAssertEqual(named, [vaultName, vaultIdentifier.uuidString])
        XCTAssertFalse(startingWindow.communityPlugins.hasRestoredViews, "The other vault's plugins have not started.")
        startingWindow.windowDidClose()
    }

    /// An iPad ends the plugins' page for its memory while another app is in front, and Graphite hears of it on its return.
    /// Coming back several times in half an hour left the plugins off (HUNT-918).
    func testAProcessTheSystemEndedWhileGraphiteWasAwayIsExcused() {
        let notificationCenter = NotificationCenter()
        let leaving = Notification.Name("GraphiteTestLeaving"), returning = Notification.Name("GraphiteTestReturning")
        let clock = ManualClock()
        let absence = ApplicationAbsence(leaving: leaving, returning: returning, notificationCenter: notificationCenter, clock: clock)
        let countAtPageStart = absence.departureCount
        XCTAssertFalse(absence.explainsEnd(ofPageStartedAt: countAtPageStart), "Graphite was never away.")

        notificationCenter.post(name: leaving, object: nil)
        XCTAssertTrue(absence.explainsEnd(ofPageStartedAt: countAtPageStart))
        XCTAssertFalse(absence.explainsEnd(ofPageStartedAt: absence.departureCount), "A page started in the background ended by itself.")
        notificationCenter.post(name: returning, object: nil)
        XCTAssertTrue(absence.explainsEnd(ofPageStartedAt: countAtPageStart))
        XCTAssertFalse(absence.explainsEnd(ofPageStartedAt: absence.departureCount), "A page started since then ended by itself.")
        clock.advance(by: .seconds(60))
        XCTAssertFalse(absence.explainsEnd(ofPageStartedAt: countAtPageStart), "It ran on after the return.")
    }

    /// A plugin that crashes WebKit as it loads was started for ever (HUNT-800).
    func testThePluginsStopStartingOnceTheirPageKeepsEnding() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("a-recorder", Self.recordingPluginSource(opensView: false))])
        let host = workspace.communityPlugins
        for _ in 0..<2 {
            let endedWebView = try XCTUnwrap(host.webView)
            host.runtimeProcessDidEnd(in: endedWebView)
            try await waitUntil("the plugins run again", timeoutSeconds: 30) {
                host.webView != nil && host.webView !== endedWebView && host.loadStates["a-recorder"] == .loaded && !host.isStartingPlugins
            }
        }
        XCTAssertNil(workspace.errorMessage)

        host.runtimeProcessDidEnd(in: try XCTUnwrap(host.webView))

        try await waitUntil("the plugins stay stopped") { host.runtimePhase == .stopped && !host.isStartingPlugins }
        XCTAssertNil(host.webView)
        XCTAssertEqual(workspace.errorMessage, CommunityPluginRestartLimit.message)
    }

    /// Ends for the system's memory, now and then and minutes into a run, do not count; those soon after a start do.
    func testAProcessThatEndsNowAndThenAlwaysStartsAgain() {
        var limit = CommunityPluginRestartLimit()
        var time = ContinuousClock.now
        for _ in 0..<12 {
            limit.didStart(at: time)
            time += .seconds(10 * 60)
            XCTAssertTrue(limit.mayStartAgain(afterEndingAt: time))
        }
        limit.didStart(at: time)
        XCTAssertTrue(limit.mayStartAgain(afterEndingAt: time + .seconds(1)))
        XCTAssertFalse(limit.mayStartAgain(afterEndingAt: time + .seconds(2)), "It ended while it started.")
    }

    /// A plugin that ended the page a few minutes into each run was started for ever (HUNT-888).
    func testAProcessThatKeepsEndingMinutesIntoItsRunsStopsStarting() {
        var limit = CommunityPluginRestartLimit()
        var time = ContinuousClock.now
        func endAfterThreeMinutes() -> Bool {
            limit.didStart(at: time)
            time += .seconds(3 * 60)
            return limit.mayStartAgain(afterEndingAt: time)
        }
        for _ in 0..<5 { XCTAssertTrue(endAfterThreeMinutes()) }
        XCTAssertFalse(endAfterThreeMinutes())
        XCTAssertTrue(endAfterThreeMinutes(), "The person started the plugins again, which begins the count anew.")
    }

    /// A plugin turned off while the plugins started still ran, shown as Running (HUNT-752).
    func testAPluginTurnedOffWhileThePluginsStartDoesNotRunAndOneTurnedOnMeanwhileDoes() async throws {
        let slowSource = """
            'use strict';
            const { Plugin } = require('obsidian');
            module.exports = class SlowPlugin extends Plugin {
                async onload() {
                    window.loadedPlugins = [this.manifest.id];
                    await new Promise((resolve) => { window.finishSlowLoad = resolve; });
                    this.addCommand({ id: 'late', name: 'Late', callback() {} });
                }
            };
            """
        let quickSource = """
            'use strict';
            const { Plugin } = require('obsidian');
            module.exports = class QuickPlugin extends Plugin {
                onload() { window.loadedPlugins.push(this.manifest.id); }
            };
            """
        let workspace = try await testBed.workspaceWithPlugins([
            ("a-slow", slowSource), ("b-turned-off", quickSource), ("c-turned-on", quickSource), ("d-kept", quickSource),
        ])
        let host = workspace.communityPlugins
        let slowPlugin = try XCTUnwrap(host.inventory.plugins.first { plugin in plugin.id == "a-slow" })
        let turnedOffPlugin = try XCTUnwrap(host.inventory.plugins.first { plugin in plugin.id == "b-turned-off" })
        let turnedOnPlugin = try XCTUnwrap(host.inventory.plugins.first { plugin in plugin.id == "c-turned-on" })
        await host.setEnabled(turnedOnPlugin, false)
        let start = Task { await host.setTurnedOnForVault(true) }
        try await waitUntil("the slow plugin is loading", timeoutSeconds: 30) { host.loadStates["a-slow"] == .loading }
        var isSlowPluginWaiting = false
        let deadline = Date.now.addingTimeInterval(20)
        while !isSlowPluginWaiting, Date.now < deadline {
            isSlowPluginWaiting = try await testBed.evaluate("return typeof window.finishSlowLoad === 'function';", in: host) as? Bool ?? false
            await Task.yield()
        }
        XCTAssertTrue(isSlowPluginWaiting)

        await host.setEnabled(slowPlugin, false)
        await host.setEnabled(turnedOffPlugin, false)
        await host.setEnabled(turnedOnPlugin, true)
        _ = try await testBed.evaluate("window.finishSlowLoad();", in: host)
        await start.value
        try await waitUntil("the last plugin loads", timeoutSeconds: 30) { host.loadStates["d-kept"] == .loaded }

        let loadedPlugins = try await testBed.evaluate("return window.loadedPlugins;", in: host) as? [String]
        XCTAssertEqual(loadedPlugins, ["a-slow", "c-turned-on", "d-kept"])
        XCTAssertEqual(host.loadStates["a-slow"], .notStarted)
        XCTAssertEqual(host.loadStates["b-turned-off"], .notStarted)
        XCTAssertEqual(host.loadStates["c-turned-on"], .loaded)
        XCTAssertFalse(host.commands.contains { command in command.id == "a-slow:late" }, "What it registered after being turned off goes too.")
    }
}
