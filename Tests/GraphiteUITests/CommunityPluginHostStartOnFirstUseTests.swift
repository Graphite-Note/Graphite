/**
 * File: CommunityPluginHostStartOnFirstUseTests.swift
 * ---------------------------------------------------
 * Layer: Tests
 * Description: Each plugin that only draws waits for its own first use when the vault opens again; a plugin seen
 *              listening to the person's actions or writing notes, or whose code or settings changed, starts
 *              with the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The plugins' page costs 80 MB or more as soon as it starts, and a plugin's index of the vault more. A
/// plugin that only draws (code blocks, sections, base views, commands) is not started with the vault: the
/// first block, command, ribbon action or settings page that needs it, or a running plugin that asks for
/// it, starts it, and the others go on waiting. What each plugin does is learnt while it runs and kept
/// across launches (`CommunityPluginStartRecord`).
@MainActor
final class CommunityPluginHostStartOnFirstUseTests: XCTestCase {
    private let testBed = CommunityPluginHostTestBed()

    override func tearDown() async throws {
        await testBed.tearDown()
    }

    /// Draws `greeting` code blocks and offers a command; nothing else.
    private static let drawingPlugin: CommunityPluginHostTestBed.PluginSource = ("greeter", """
        'use strict';
        const { Plugin } = require('obsidian');
        module.exports = class GreeterPlugin extends Plugin {
            onload() {
                this.registerMarkdownCodeBlockProcessor('greeting', (source, element) => { element.createEl('b', { text: 'Hello ' + source.trim() }); });
                this.addCommand({ id: 'say', name: 'Say hello', callback: () => { window.saidHello = true; } });
            }
        };
        """)

    /// Follows the notes the person opens, as Recent Files does.
    private static let listeningPlugin: CommunityPluginHostTestBed.PluginSource = ("follower", """
        'use strict';
        const { Plugin } = require('obsidian');
        module.exports = class FollowerPlugin extends Plugin {
            onload() { this.registerEvent(this.app.workspace.on('file-open', () => {})); }
        };
        """)

    /// Gives the page's body a class and a variable that themes and snippets read, as a theme's own settings plugin does.
    private static let stylingPlugin: CommunityPluginHostTestBed.PluginSource = ("styler", """
        'use strict';
        const { Plugin } = require('obsidian');
        module.exports = class StylerPlugin extends Plugin {
            onload() {
                document.body.classList.add('tinted-headings');
                document.body.style.setProperty('--heading-tint', 'teal');
            }
        };
        """)

    /// Writes a note of the vault, outside its own folder, after the layout is ready.
    private static let writingPlugin: CommunityPluginHostTestBed.PluginSource = ("writer", """
        'use strict';
        const { Plugin } = require('obsidian');
        module.exports = class WriterPlugin extends Plugin {
            onload() {
                this.app.workspace.onLayoutReady(async () => {
                    if (!this.app.vault.getAbstractFileByPath('Made.md')) await this.app.vault.create('Made.md', 'Made.\\n');
                });
            }
        };
        """)

    /// Draws `count` blocks and keeps the notes the vault told it were modified, as an index does; it reads
    /// `Other.md` once the layout is ready, as an index built from the whole vault does.
    private static let indexingPlugin: CommunityPluginHostTestBed.PluginSource = ("indexer", """
        'use strict';
        const { Plugin } = require('obsidian');
        module.exports = class IndexerPlugin extends Plugin {
            onload() {
                window.modifiedPaths = [];
                this.registerEvent(this.app.vault.on('modify', (file) => { window.modifiedPaths.push(file.path); }));
                this.registerMarkdownCodeBlockProcessor('count', (source, element) => { element.setText('Counted'); });
                this.app.workspace.onLayoutReady(async () => {
                    window.otherText = await this.app.vault.read(this.app.vault.getAbstractFileByPath('Other.md'));
                });
            }
        };
        """)

    /// Draws inline queries (`= …` in inline code) in any section of a note, as Dataview's post-processor does.
    private static let inlineQueryPlugin: CommunityPluginHostTestBed.PluginSource = ("inline-query", """
        'use strict';
        const { Plugin } = require('obsidian');
        module.exports = class InlineQueryPlugin extends Plugin {
            onload() {
                this.registerMarkdownPostProcessor((element) => {
                    for (const code of element.querySelectorAll('code')) {
                        if (!code.textContent.startsWith('= ')) continue;
                        code.replaceWith(createEl('span', { cls: 'inline-result', text: 'Answer to ' + code.textContent.slice(2) }));
                    }
                });
            }
        };
        """)

    /// Offers a view for the sidebar and opens it only when asked to.
    private static let viewingPlugin: CommunityPluginHostTestBed.PluginSource = ("viewer", """
        'use strict';
        const { Plugin, ItemView } = require('obsidian');
        class AgendaView extends ItemView {
            getViewType() { return 'agenda'; }
            getDisplayText() { return 'Agenda'; }
            async onOpen() { this.contentEl.setText('Agenda'); }
        }
        module.exports = class ViewerPlugin extends Plugin {
            onload() { this.registerView('agenda', (leaf) => new AgendaView(leaf)); }
        };
        """)

    /// Draws `prefix` blocks with its settings' prefix, and saves its settings again, unchanged, once the layout
    /// is ready, as Omnisearch does at each start.
    private static let settingsPlugin: CommunityPluginHostTestBed.PluginSource = ("saver", """
        'use strict';
        const { Plugin } = require('obsidian');
        module.exports = class SaverPlugin extends Plugin {
            async onload() {
                const settings = Object.assign({ prefix: '=' }, await this.loadData());
                this.registerMarkdownCodeBlockProcessor('prefix', (source, element) => { element.setText(settings.prefix); });
                this.app.workspace.onLayoutReady(async () => { await this.saveData(settings); window.savedSettings = true; });
            }
        };
        """)

    /// The settings file as the runtime's `saveData` writes `{ prefix: '=' }`.
    private static let savedSettings = "{\n  \"prefix\": \"=\"\n}"

    /// The plugin writes its settings a little after it is recorded; a change made before that would be written over.
    private func waitUntilSettingsAreSaved(by workspace: WorkspaceModel) async throws {
        try await waitUntil("the plugin saved its settings again") {
            (try? await self.testBed.evaluate("return window.savedSettings === true;", in: workspace.communityPlugins)) as? Bool == true
        }
    }

    private static let note = "```greeting\nworld\n```\n"

    /// Runs the vault's plugins once, until their record is saved.
    private func runOnce(_ vault: URL, plugins: [CommunityPluginHostTestBed.PluginSource],
                         recorded isRecorded: @escaping @MainActor (CommunityPluginStartRecord) -> Bool) async throws -> WorkspaceModel {
        let workspace = try await testBed.openWorkspace(at: vault, expectedPluginCount: plugins.count)
        let host = workspace.communityPlugins
        await host.setTurnedOnForVault(true)
        for plugin in plugins {
            try await waitUntil("\(plugin.identifier) loads", timeoutSeconds: 30) { host.loadStates[plugin.identifier] == .loaded }
        }
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        try await waitUntil("what the plugins did is recorded", timeoutSeconds: 10) { isRecorded(host.startRecord(for: vaultIdentifier)) }
        return workspace
    }

    /// Opens the vault again in its window, which unloads its plugins and gives it a new host, as a relaunch does.
    private func reopen(_ vault: URL, in workspace: WorkspaceModel, pluginCount: Int) async throws -> CommunityPluginHost {
        let earlierHost = workspace.communityPlugins
        _ = try await testBed.openWorkspace(at: vault, expectedPluginCount: pluginCount, in: workspace)
        let host = workspace.communityPlugins
        XCTAssertFalse(host === earlierHost, "Opening the vault again starts from a new host.")
        XCTAssertNil(earlierHost.webView, "The earlier plugins unloaded.")
        try await waitUntil("the plugins are listed and started or left waiting", timeoutSeconds: 30) { !host.isStartingPlugins }
        return host
    }

    func testADrawingPluginWaitsWhenTheVaultOpensAgainAndItsBlockDrawsOnFirstOpen() async throws {
        let vault = try testBed.makeVault(plugins: [Self.drawingPlugin], files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: [Self.drawingPlugin]) { record in
            record.plugins["greeter"]?.codeBlockLanguages == ["greeting"] && record.plugins["greeter"]?.commands.map(\.id) == ["greeter:say"]
        }

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertTrue(host.isWaitingForFirstUse)
        XCTAssertNil(host.webView, "No plugins' page runs until a plugin is needed.")
        XCTAssertEqual(host.codeBlockLanguages, ["greeting"], "The reading view knows the plugin's blocks before it runs.")
        XCTAssertEqual(host.commands.map(\.id), ["greeter:say"], "The command palette lists the plugin's command before it runs.")

        let block = CommunityPluginShownCodeBlock(host: host)
        let request = CommunityPluginReadingBlockRequest(kind: .codeBlock(language: "greeting"), source: "world", note: try VaultPath("Note.md"),
                                                         firstLine: 0, lineCount: 3)
        await block.draw(request, width: 400)
        guard case .drawn(let html) = block.appearance else { return XCTFail("The block is drawn on its first open: \(block.appearance)") }
        XCTAssertTrue(html.contains("Hello world"), html)
        XCTAssertFalse(host.isWaitingForFirstUse)
        XCTAssertEqual(host.loadStates["greeter"], .loaded)
        block.release()
    }

    func testOpeningANoteWithAWaitingPluginsBlockStartsItBeforeTheNoteIsDrawn() async throws {
        let vault = try testBed.makeVault(plugins: [Self.drawingPlugin], files: ["Note.md": Self.note, "Plain.md": "Plain.\n"])
        let workspace = try await runOnce(vault, plugins: [Self.drawingPlugin]) { record in record.plugins["greeter"]?.codeBlockLanguages == ["greeting"] }

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        await workspace.open(try VaultPath("Plain.md"), placement: .currentTab)
        host.activeDocumentDidChange() // as the window does when the focused note changes
        XCTAssertTrue(host.isWaitingForFirstUse, "A note without the plugin's blocks leaves it waiting.")
        XCTAssertTrue(host.isStartingPlugin(drawingLanguage: "greeting"), "Its block would say the plugin is starting.")

        await workspace.open(try VaultPath("Note.md"), placement: .currentTab)
        host.activeDocumentDidChange()
        try await waitUntil("opening the note starts the plugin", timeoutSeconds: 30) { host.loadStates["greeter"] == .loaded }
        XCTAssertFalse(host.isWaitingForFirstUse)
        XCTAssertFalse(host.isStartingPlugin(drawingLanguage: "greeting"))
    }

    func testANoteUsesThePluginsOfItsBlocksAndItsInlineQueries() {
        func pluginsUsed(_ text: String, prefixes: [String] = ["=", "$="]) -> Set<String> {
            CommunityPluginStartRecord.pluginsUsed(inNote: text, languageOwners: ["dataview": "dataview", "greeting": "greeter"], inlineQueryPrefixes: prefixes)
        }
        XCTAssertEqual(pluginsUsed("Intro\n```dataview\nLIST\n```\n"), ["dataview"])
        XCTAssertEqual(pluginsUsed("> ~~~Greeting {.wide}\n> world\n> ~~~\n"), ["greeter"])
        XCTAssertEqual(pluginsUsed("Total: `= this.count`\n"), ["dataview"])
        XCTAssertEqual(pluginsUsed("Total: `$= dv.pages().length`\n\n```greeting\n```\n"), ["dataview", "greeter"])
        XCTAssertEqual(pluginsUsed("```swift\nlet a = 1\n```\n`code`\n"), [])
        XCTAssertEqual(pluginsUsed("Total: `= this.count`\n", prefixes: []), [])
    }

    func testANoteUsesThePluginOfABlockOpenedOnAListMarkersLine() {
        func pluginsUsed(_ text: String) -> Set<String> {
            CommunityPluginStartRecord.pluginsUsed(inNote: text, languageOwners: ["greeting": "greeter", "ABC": "music"], inlineQueryPrefixes: [])
        }
        XCTAssertEqual(pluginsUsed("- ```greeting\n  world\n  ```\n"), ["greeter"])
        XCTAssertEqual(pluginsUsed("Text\n\n  2) ~~~greeting\n     world\n     ~~~\n"), ["greeter"])
        XCTAssertEqual(pluginsUsed("> * ```greeting\r\n>   world\r\n>   ```\r\n"), ["greeter"])
        XCTAssertEqual(pluginsUsed("- ```swift\n  let greeting = 1\n  ```\n- greeting\n"), [])
        XCTAssertEqual(pluginsUsed("- ```greeting``` is written like this\n"), [], "Inline code is no block.")
        XCTAssertEqual(pluginsUsed("```ABC\nX:1\n```\n"), ["music"], "A language registered with capitals is found as written.")
    }

    func testDataviewsInlineQueryPrefixesComeFromItsSettingsOrItsDefaults() {
        XCTAssertEqual(CommunityPluginStartRecord.dataviewInlineQueryPrefixes(settings: nil), ["=", "$="])
        XCTAssertEqual(CommunityPluginStartRecord.dataviewInlineQueryPrefixes(settings: Data("{\"refreshInterval\": 2500}".utf8)), ["=", "$="])
        XCTAssertEqual(CommunityPluginStartRecord.dataviewInlineQueryPrefixes(settings: Data("{\"inlineQueryPrefix\": \"dv:\", \"inlineJsQueryPrefix\": \"\"}".utf8)), ["dv:"])
        XCTAssertEqual(CommunityPluginStartRecord.dataviewInlineQueryPrefixes(settings: Data("not json".utf8)), ["=", "$="])
    }

    func testARecordedCommandStartsTheWaitingPluginAndRuns() async throws {
        let vault = try testBed.makeVault(plugins: [Self.drawingPlugin], files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: [Self.drawingPlugin]) { record in record.plugins["greeter"]?.commands.isEmpty == false }

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertTrue(host.isWaitingForFirstUse)
        let command = try XCTUnwrap(host.commands.first { command in command.id == "greeter:say" })
        await host.run(command)
        let saidHello = try await testBed.evaluate("return window.saidHello === true;", in: host) as? Bool
        XCTAssertEqual(saidHello, true, "The command ran in the plugin it started.")
    }

    func testAPluginListeningToTheVaultWaitsAndReadsTheVaultAsItIsWhenItStarts() async throws {
        let vault = try testBed.makeVault(plugins: [Self.indexingPlugin], files: ["Note.md": "```count\n```\n", "Other.md": "Other.\n"])
        let workspace = try await runOnce(vault, plugins: [Self.indexingPlugin]) { record in
            record.plugins["indexer"]?.activities.contains("listens:vault:modify") == true && record.plugins["indexer"]?.codeBlockLanguages == ["count"]
        }

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertTrue(host.isWaitingForFirstUse, "Listening to the vault alone does not start a plugin with the vault.")
        // Another app (or Graphite's editor) changes a note while the plugin waits.
        try Data("Changed.\n".utf8).write(to: vault.appendingPathComponent("Other.md"))

        await host.startForFirstUse(of: ["indexer"]) // as the first block the plugin draws would
        try await waitUntil("the plugin reads the note as it is when it starts", timeoutSeconds: 10) {
            (try? await self.testBed.evaluate("return window.otherText;", in: host)) as? String == "Changed.\n"
        }
        let modifiedPaths = try await testBed.evaluate("return window.modifiedPaths;", in: host) as? [String]
        XCTAssertEqual(modifiedPaths, [], "A change made before the plugin started is not told to it again as a change.")
    }

    func testAPluginDrawingInlineQueriesWaitsAndANoteWithOnlyAnInlineQueryDrawsOnFirstOpen() async throws {
        let note = "Total: `= 1 + 1`\n"
        let vault = try testBed.makeVault(plugins: [Self.inlineQueryPlugin], files: ["Note.md": note])
        let workspace = try await runOnce(vault, plugins: [Self.inlineQueryPlugin]) { record in record.plugins["inline-query"]?.drawsSections == true }

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertTrue(host.isWaitingForFirstUse)
        XCTAssertTrue(host.runsMarkdownPostProcessors, "The reading view offers every section of a note to the waiting plugin.")
        let block = CommunityPluginShownCodeBlock(host: host)
        let request = CommunityPluginReadingBlockRequest(kind: .section, source: note.trimmingCharacters(in: .newlines), note: try VaultPath("Note.md"),
                                                         firstLine: 0, lineCount: 1)
        await block.draw(request, width: 400)
        guard case .drawn(let html) = block.appearance else { return XCTFail("The inline query is drawn on the note's first open: \(block.appearance)") }
        XCTAssertTrue(html.contains("Answer to 1 + 1"), html)
        XCTAssertFalse(host.isWaitingForFirstUse)
        block.release()
    }

    func testAPluginSavingItsSettingsAgainUnchangedStillWaits() async throws {
        let vault = try testBed.makeVault(plugins: [Self.settingsPlugin], files: ["Note.md": "```prefix\n```\n"])
        try Data(Self.savedSettings.utf8).write(to: vault.appendingPathComponent(".obsidian/plugins/saver/data.json"))
        let workspace = try await runOnce(vault, plugins: [Self.settingsPlugin]) { record in record.plugins["saver"]?.codeBlockLanguages == ["prefix"] }
        try await waitUntilSettingsAreSaved(by: workspace)

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertTrue(host.isWaitingForFirstUse, "The same settings, written again, are the plugin already seen.")
    }

    func testAPluginWhoseSettingsChangedStartsWhenTheVaultOpensAndIsLearntAgain() async throws {
        let vault = try testBed.makeVault(plugins: [Self.settingsPlugin], files: ["Note.md": "```prefix\n```\n"])
        try Data(Self.savedSettings.utf8).write(to: vault.appendingPathComponent(".obsidian/plugins/saver/data.json"))
        let workspace = try await runOnce(vault, plugins: [Self.settingsPlugin]) { record in record.plugins["saver"] != nil }
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let earlierFingerprint = try XCTUnwrap(workspace.communityPlugins.startRecord(for: vaultIdentifier).plugins["saver"]?.fingerprint)
        try await waitUntilSettingsAreSaved(by: workspace)
        // The person (or another device) changes the plugin's settings, which may make it do more.
        try Data("{\n  \"prefix\": \"?\"\n}".utf8).write(to: vault.appendingPathComponent(".obsidian/plugins/saver/data.json"))

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertFalse(host.isWaitingForFirstUse, "A plugin's new settings may make it do more than it did.")
        try await waitUntil("the plugin starts with the vault and is recorded again", timeoutSeconds: 30) {
            host.loadStates["saver"] == .loaded && host.startRecord(for: vaultIdentifier).plugins["saver"]?.fingerprint != earlierFingerprint
        }
    }

    // MARK: Each plugin's own first use

    /// Draws `farewell` blocks and has a ribbon button.
    private static let otherDrawingPlugin: CommunityPluginHostTestBed.PluginSource = ("parting", """
        'use strict';
        const { Plugin } = require('obsidian');
        module.exports = class PartingPlugin extends Plugin {
            onload() {
                this.registerMarkdownCodeBlockProcessor('farewell', (source, element) => { element.createEl('b', { text: 'Goodbye ' + source.trim() }); });
                this.addRibbonIcon('hand', 'Leave', () => { window.saidGoodbye = true; });
            }
        };
        """)

    /// Draws `borrowed` blocks with what another plugin (`greeter`) says it is.
    private static let askingPlugin: CommunityPluginHostTestBed.PluginSource = ("asker", """
        'use strict';
        const { Plugin } = require('obsidian');
        module.exports = class AskerPlugin extends Plugin {
            onload() {
                this.registerMarkdownCodeBlockProcessor('borrowed', (source, element) => {
                    const greeter = this.app.plugins.getPlugin('greeter');
                    element.setText(greeter ? 'With ' + greeter.manifest.id : 'Alone');
                });
            }
        };
        """)

    private func draw(_ language: String, source: String, in host: CommunityPluginHost) async throws -> String {
        let block = CommunityPluginShownCodeBlock(host: host)
        defer { block.release() }
        await block.draw(CommunityPluginReadingBlockRequest(kind: .codeBlock(language: language), source: source, note: try VaultPath("Note.md"), firstLine: 0, lineCount: 3),
                         width: 400)
        guard case .drawn(let html) = block.appearance else {
            XCTFail("The “\(language)” block is not drawn: \(block.appearance)")
            return ""
        }
        return html
    }

    func testDrawingOnePluginsBlockStartsThatPluginAloneAndTheOtherAtItsOwnFirstUse() async throws {
        let plugins = [Self.drawingPlugin, Self.otherDrawingPlugin]
        let vault = try testBed.makeVault(plugins: plugins, files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: plugins) { record in
            record.plugins["greeter"]?.commands.isEmpty == false && record.plugins["parting"]?.ribbonTitles == ["Leave"]
        }

        let host = try await reopen(vault, in: workspace, pluginCount: 2)
        XCTAssertEqual(Set(host.waitingPlugins.keys), ["greeter", "parting"])
        XCTAssertNil(host.webView)
        let greeting = try await draw("greeting", source: "world", in: host)
        XCTAssertTrue(greeting.contains("Hello world"), greeting)
        XCTAssertEqual(host.loadStates["greeter"], .loaded)
        XCTAssertEqual(host.loadStates["parting"], .notStarted, "The other plugin goes on waiting.")
        XCTAssertEqual(Set(host.waitingPlugins.keys), ["parting"])
        XCTAssertEqual(host.codeBlockLanguages, ["greeting", "farewell"], "What the waiting plugin draws is still known.")
        XCTAssertEqual(host.commands.map(\.id), ["greeter:say"], "A plugin's own command replaces the recorded one.")
        XCTAssertFalse(host.isStartingPlugin(drawingLanguage: "greeting"))
        XCTAssertTrue(host.isStartingPlugin(drawingLanguage: "farewell"))

        let ribbonAction = try XCTUnwrap(host.ribbonActions.first { action in action.title == "Leave" })
        await host.run(ribbonAction)
        XCTAssertEqual(host.loadStates["parting"], .loaded, "Its ribbon button starts it, in the page that runs already.")
        let saidGoodbye = try await testBed.evaluate("return window.saidGoodbye === true;", in: host) as? Bool
        XCTAssertEqual(saidGoodbye, true)
        XCTAssertFalse(host.isWaitingForFirstUse)
        XCTAssertEqual(host.ribbonActions.filter { action in action.title == "Leave" }.count, 1)
        XCTAssertTrue(host.notices.isEmpty, "Nothing says the plugin is starting once it has.")
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        try await waitUntil("both are recorded under the code they ran") {
            let record = host.startRecord(for: vaultIdentifier)
            return record.plugins["greeter"]?.codeBlockLanguages == ["greeting"] && record.plugins["parting"]?.codeBlockLanguages == ["farewell"]
        }
    }

    func testAPluginThatAsksForAWaitingOneStartsItAndNextTimeTheyStartTogether() async throws {
        let plugins = [Self.askingPlugin, Self.drawingPlugin]
        let vault = try testBed.makeVault(plugins: plugins, files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: plugins) { record in
            record.plugins["asker"]?.codeBlockLanguages == ["borrowed"] && record.plugins["greeter"]?.codeBlockLanguages == ["greeting"]
        }

        let host = try await reopen(vault, in: workspace, pluginCount: 2)
        let first = try await draw("borrowed", source: "", in: host)
        XCTAssertTrue(first.contains("Alone"), "Asked for the first time, the plugin is not there yet: \(first)")
        try await waitUntil("asking for it starts it", timeoutSeconds: 30) { host.loadStates["greeter"] == .loaded }
        let second = try await draw("borrowed", source: " ", in: host)
        XCTAssertTrue(second.contains("With greeter"), second)
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        try await waitUntil("the use is recorded") { host.startRecord(for: vaultIdentifier).plugins["asker"]?.activities.contains("uses:greeter") == true }

        let laterHost = try await reopen(vault, in: workspace, pluginCount: 2)
        XCTAssertEqual(Set(laterHost.waitingPlugins.keys), ["asker", "greeter"])
        let later = try await draw("borrowed", source: "", in: laterHost)
        XCTAssertTrue(later.contains("With greeter"), "The plugins start together: \(later)")
    }

    /// Another plugin's view opening or closing forgot the sidebar views of the plugins still to load, so these
    /// views did not come back when their plugins started.
    func testASidebarViewStaysSavedWhileItsPluginWaitsAndOpensWhenItStarts() async throws {
        let vault = try testBed.makeVault(plugins: [Self.viewingPlugin])
        let workspace = try await runOnce(vault, plugins: [Self.viewingPlugin]) { record in
            record.plugins["viewer"]?.activities.contains("registersView:agenda") == true
        }
        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertTrue(host.hasPluginStillToLoad(showing: "agenda"))
        XCTAssertFalse(host.hasPluginStillToLoad(showing: "calendar"))
        let agenda = SavedTabLayout.PluginView(viewType: "agenda", state: "{}")
        let calendar = SavedTabLayout.PluginView(viewType: "calendar", state: "{}")
        workspace.restorableSidebarPluginViews = ([agenda, calendar], "agenda")

        host.hasRestoredViews = true
        workspace.pluginViewsDidChange()
        XCTAssertEqual(workspace.restorableSidebarPluginViews.views, [agenda], "No plugin still to load shows the calendar.")

        await host.startForFirstUse(of: ["viewer"])
        try await waitUntil("the view opens with its plugin", timeoutSeconds: 10) { host.sidebarViews.map(\.viewType) == ["agenda"] }
        XCTAssertFalse(host.hasPluginStillToLoad(showing: "agenda"))
    }

    func testAPluginFollowingOpenedNotesStartsWithTheVaultBesideOneThatWaits() async throws {
        let plugins = [Self.drawingPlugin, Self.listeningPlugin]
        let vault = try testBed.makeVault(plugins: plugins, files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: plugins) { record in
            record.plugins["follower"]?.activities.contains("listens:workspace:file-open") == true && record.plugins["greeter"] != nil
        }

        let host = try await reopen(vault, in: workspace, pluginCount: 2)
        try await waitUntil("the plugin that follows the person starts with the vault", timeoutSeconds: 30) { host.loadStates["follower"] == .loaded }
        XCTAssertEqual(host.loadStates["greeter"], .notStarted)
        XCTAssertEqual(Set(host.waitingPlugins.keys), ["greeter"])
        XCTAssertEqual(host.commands.map(\.id), ["greeter:say"], "The waiting plugin's command is listed beside what the running one offers.")
        let greeting = try await draw("greeting", source: "world", in: host)
        XCTAssertTrue(greeting.contains("Hello world"), greeting)
    }

    func testAFirstUseWhileOtherPluginsStartWithTheVaultLoadsThePluginAfterThem() async throws {
        let plugins = [Self.drawingPlugin, Self.listeningPlugin]
        let vault = try testBed.makeVault(plugins: plugins, files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: plugins) { record in
            record.plugins["follower"]?.activities.contains("listens:workspace:file-open") == true && record.plugins["greeter"]?.codeBlockLanguages == ["greeting"]
        }

        _ = try await testBed.openWorkspace(at: vault, expectedPluginCount: 2, in: workspace)
        let host = workspace.communityPlugins
        try await waitUntil("the vault's start begins", timeoutSeconds: 30) { host.isRuntimeRunning && host.isWaitingForFirstUse }
        let greeting = try await draw("greeting", source: "world", in: host)
        XCTAssertTrue(greeting.contains("Hello world"), greeting)
        XCTAssertEqual(host.loadStates["follower"], .loaded)
    }

    func testAPluginTurnedOffWhileItWaitsOffersNothingMoreAndTheOthersWaitOn() async throws {
        let plugins = [Self.drawingPlugin, Self.otherDrawingPlugin]
        let vault = try testBed.makeVault(plugins: plugins, files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: plugins) { record in
            record.plugins["greeter"]?.codeBlockLanguages == ["greeting"] && record.plugins["parting"]?.codeBlockLanguages == ["farewell"]
        }

        let host = try await reopen(vault, in: workspace, pluginCount: 2)
        await host.setEnabled(try XCTUnwrap(host.inventory.plugins.first { plugin in plugin.id == "greeter" }), false)
        XCTAssertEqual(Set(host.waitingPlugins.keys), ["parting"])
        XCTAssertEqual(host.codeBlockLanguages, ["farewell"])
        XCTAssertTrue(host.commands.isEmpty)
        XCTAssertNil(host.webView)
    }

    /// Turning a running plugin off makes it take back its blocks and commands. Recorded so, a plugin turned on again waited
    /// at the next start with nothing to start it: its blocks stayed plain code.
    func testTurningARunningPluginOffKeepsWhatIsRecordedOfIt() async throws {
        let plugins = [Self.drawingPlugin, Self.listeningPlugin]
        let vault = try testBed.makeVault(plugins: plugins, files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: plugins) { record in
            record.plugins["greeter"]?.codeBlockLanguages == ["greeting"] && record.plugins["greeter"]?.commands.map(\.id) == ["greeter:say"]
                && record.plugins["follower"] != nil
        }
        let host = workspace.communityPlugins
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let greeter = try XCTUnwrap(host.inventory.plugins.first { plugin in plugin.id == "greeter" })
        await host.setEnabled(greeter, false)
        try await waitUntil("the plugin takes back what it offers") { host.codeBlockLanguages.isEmpty && host.commands.isEmpty }
        XCTAssertEqual(host.startRecord(for: vaultIdentifier).plugins["greeter"]?.codeBlockLanguages, ["greeting"])
        XCTAssertEqual(host.startRecord(for: vaultIdentifier).plugins["greeter"]?.commands.map(\.id), ["greeter:say"])

        await host.setEnabled(greeter, true)
        XCTAssertEqual(host.loadStates["greeter"], .loaded)
        let laterHost = try await reopen(vault, in: workspace, pluginCount: 2)
        XCTAssertEqual(laterHost.codeBlockLanguages, ["greeting"], "Its blocks start it.")
    }

    /// Another device turned a waiting plugin off: its first use loaded nothing, and whatever waited for it never went on.
    func testAPluginTurnedOffElsewhereWaitsNoLongerOnceThePluginsAreListedAgain() async throws {
        let plugins = [Self.drawingPlugin, Self.listeningPlugin]
        let vault = try testBed.makeVault(plugins: plugins, files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: plugins) { record in
            record.plugins["follower"]?.activities.contains("listens:workspace:file-open") == true
                && record.plugins["greeter"]?.codeBlockLanguages == ["greeting"]
        }
        let host = try await reopen(vault, in: workspace, pluginCount: 2)
        XCTAssertEqual(Set(host.waitingPlugins.keys), ["greeter"])

        try Data("[\"follower\"]".utf8).write(to: vault.appendingPathComponent(".obsidian/community-plugins.json"))
        await host.reloadInventory()
        XCTAssertTrue(host.waitingPlugins.isEmpty)
        XCTAssertTrue(host.codeBlockLanguages.isEmpty, "Nothing it offered stands in for it.")
        XCTAssertTrue(host.commands.isEmpty)
        try await waitUntil("the plugin that runs goes on", timeoutSeconds: 30) { host.loadStates["follower"] == .loaded }
    }

    /// Another device is updating a plugin, and its `main.js` is missing for a moment: it stayed off until the next launch.
    func testAPluginWhoseFilesWereMissingStartsOnceTheyAreBack() async throws {
        let vault = try testBed.makeVault(plugins: [Self.drawingPlugin], files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: [Self.drawingPlugin]) { record in record.plugins["greeter"]?.codeBlockLanguages == ["greeting"] }
        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertEqual(Set(host.waitingPlugins.keys), ["greeter"])

        let script = vault.appendingPathComponent(".obsidian/plugins/greeter/main.js")
        let code = try Data(contentsOf: script)
        try FileManager.default.removeItem(at: script)
        await host.reloadInventory()
        XCTAssertTrue(host.waitingPlugins.isEmpty)
        guard case .notLoadable = host.loadStates["greeter"] else { return XCTFail("It has no code: \(String(describing: host.loadStates["greeter"]))") }

        try code.write(to: script)
        await host.pluginFilesMayHaveChanged([script])
        try await waitUntil("the plugin starts without a relaunch", timeoutSeconds: 30) { host.loadStates["greeter"] == .loaded }
        XCTAssertEqual(host.codeBlockLanguages, ["greeting"])
    }

    func testWhichPluginsWaitIsDecidedForEachOfThem() {
        func entry(_ activities: Set<String> = []) -> CommunityPluginStartRecord.Plugin { CommunityPluginStartRecord.Plugin(fingerprint: "same", activities: activities) }
        let record = CommunityPluginStartRecord(plugins: [
            "calendar": entry(["listens:workspace:file-open", "registersView:calendar"]), "drawer": entry(), "changed": entry(),
            "viewer": entry(["registersView:board"]), "helper": entry(["uses:library"]), "library": entry(), "writer": entry(["writes", "uses:helper"]),
        ])
        func waiting(_ enabledPlugins: [String], viewTypes: Set<String> = []) -> Set<String> {
            var fingerprints = Dictionary(uniqueKeysWithValues: enabledPlugins.map { pluginIdentifier in (pluginIdentifier, "same") })
            fingerprints["changed"] = "another"
            return Set(record.waitingPlugins(among: enabledPlugins, fingerprints: fingerprints, viewTypesToRestore: viewTypes, showsVaultStyles: false).keys)
        }
        XCTAssertEqual(waiting(["calendar", "changed", "drawer", "unseen"]), ["drawer"], "A plugin that follows the person, is new or changed keeps none of the others from waiting.")
        XCTAssertEqual(waiting(["drawer", "viewer"], viewTypes: ["board"]), ["drawer"], "A view to show again starts its plugin.")
        XCTAssertEqual(waiting(["drawer", "viewer"], viewTypes: ["another-view"]), ["drawer", "viewer"])
        XCTAssertEqual(waiting(["helper", "library", "drawer"]), ["helper", "library", "drawer"])
        XCTAssertEqual(waiting(["helper", "library", "drawer", "writer"]), ["drawer"], "The plugins a starting one uses, and those these use, start with it.")
        XCTAssertEqual(record.withPluginsTheyUse(["writer"]), ["writer", "helper", "library"])
    }

    func testAPluginSeenWritingANoteStartsWhenTheVaultOpens() async throws {
        let vault = try testBed.makeVault(plugins: [Self.writingPlugin])
        let workspace = try await runOnce(vault, plugins: [Self.writingPlugin]) { record in record.plugins["writer"]?.activities.contains("writes") == true }

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertFalse(host.isWaitingForFirstUse)
        try await waitUntil("the plugin starts with the vault", timeoutSeconds: 30) { host.loadStates["writer"] == .loaded }
    }

    func testAPluginThatStylesThePageStartsWithAVaultThatShowsASnippetAndWaitsInOneThatShowsNone() async throws {
        let plugins = [Self.stylingPlugin, Self.drawingPlugin]
        let vault = try testBed.makeVault(plugins: plugins, files: ["Note.md": Self.note, ".obsidian/snippets/headings.css": "h1 { color: var(--heading-tint); }"])
        let workspace = try await runOnce(vault, plugins: plugins) { record in
            record.plugins["styler"]?.activities.contains("styles") == true && record.plugins["greeter"] != nil
        }
        let hostWithoutStyles = try await reopen(vault, in: workspace, pluginCount: 2)
        XCTAssertEqual(Set(hostWithoutStyles.waitingPlugins.keys), ["styler", "greeter"], "Without a theme or snippets, notes take no plugin's styles.")

        workspace.updateVaultAppearance { appearance in appearance.enabledCssSnippets = ["headings"] }
        try await waitUntil("a snippet turned on starts the plugin that styles the page", timeoutSeconds: 30) { hostWithoutStyles.loadStates["styler"] == .loaded }
        XCTAssertEqual(Set(hostWithoutStyles.waitingPlugins.keys), ["greeter"])
        await workspace.saveVaultAppearanceNow()

        let host = try await reopen(vault, in: workspace, pluginCount: 2)
        XCTAssertEqual(Set(host.waitingPlugins.keys), ["greeter"])
        try await waitUntil("the plugin's variables reach the notes' theme", timeoutSeconds: 30) { host.pluginBodyStyle.contains("--heading-tint") }
        XCTAssertTrue(host.pluginBodyClasses.contains("tinted-headings"))
    }

    func testAPluginWhoseCodeChangedStartsWhenTheVaultOpens() async throws {
        let vault = try testBed.makeVault(plugins: [Self.drawingPlugin], files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: [Self.drawingPlugin]) { record in record.plugins["greeter"] != nil }
        let script = vault.appendingPathComponent(".obsidian/plugins/greeter/main.js")
        try Data((Self.drawingPlugin.source + "\n// updated\n").utf8).write(to: script)

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertFalse(host.isWaitingForFirstUse, "A plugin's new code may do more than its old code did.")
        try await waitUntil("the plugin starts with the vault", timeoutSeconds: 30) { host.loadStates["greeter"] == .loaded }
    }

    func testOnlyListeningToTheVaultAndItsIndexLetsAPluginWait() {
        func waits(_ activities: Set<String>, showsVaultStyles: Bool = false) -> Bool {
            CommunityPluginStartRecord.waitsForFirstUse(activities, showsVaultStyles: showsVaultStyles)
        }
        XCTAssertTrue(waits([]))
        XCTAssertTrue(waits(["listens:vault:modify", "listens:metadataCache:resolved", "listens:workspace:layout-change"], showsVaultStyles: true))
        for activity in ["listens:workspace:file-open", "listens:workspace:editor-menu", "writes", "suggests", "showsFiles"] {
            XCTAssertFalse(waits([activity]), activity)
        }
        XCTAssertTrue(waits(["styles"]))
        XCTAssertFalse(waits(["styles"], showsVaultStyles: true), "Notes shown with the vault's theme take the plugin's styles.")
    }

    func testTheFingerprintChangesWithTheVersionTheSizeTheModificationTimeOrTheSettings() {
        let modified = Date(timeIntervalSince1970: 1_000)
        let script: [FileAttributeKey: Any] = [.size: NSNumber(value: 10), .modificationDate: modified]
        let settings = Data("{\"prefix\": \"=\"}".utf8)
        let fingerprint = CommunityPluginStartRecord.fingerprint(version: "1.0.0", mainScriptAttributes: script, settings: settings)
        XCTAssertNotNil(fingerprint)
        XCTAssertEqual(fingerprint, CommunityPluginStartRecord.fingerprint(version: "1.0.0", mainScriptAttributes: script, settings: settings))
        XCTAssertNotEqual(fingerprint, CommunityPluginStartRecord.fingerprint(version: "1.0.1", mainScriptAttributes: script, settings: settings))
        XCTAssertNotEqual(fingerprint, CommunityPluginStartRecord.fingerprint(version: "1.0.0",
            mainScriptAttributes: [.size: NSNumber(value: 11), .modificationDate: modified], settings: settings))
        XCTAssertNotEqual(fingerprint, CommunityPluginStartRecord.fingerprint(version: "1.0.0",
            mainScriptAttributes: [.size: NSNumber(value: 10), .modificationDate: modified.addingTimeInterval(1)], settings: settings))
        XCTAssertNotEqual(fingerprint, CommunityPluginStartRecord.fingerprint(version: "1.0.0", mainScriptAttributes: script, settings: Data("{}".utf8)))
        XCTAssertNotEqual(fingerprint, CommunityPluginStartRecord.fingerprint(version: "1.0.0", mainScriptAttributes: script, settings: nil))
        XCTAssertNil(CommunityPluginStartRecord.fingerprint(version: "1.0.0", mainScriptAttributes: nil, settings: settings),
                     "A plugin whose code cannot be read starts with the vault.")
    }
}
