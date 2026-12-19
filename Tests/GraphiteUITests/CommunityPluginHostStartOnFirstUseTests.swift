/**
 * File: CommunityPluginHostStartOnFirstUseTests.swift
 * ---------------------------------------------------
 * Layer: Tests
 * Description: Plugins that only draw wait for their first use when the vault opens again; a plugin seen
 *              listening to the person's actions or writing notes, or whose code or settings changed, starts
 *              with the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 19/12/2026
 */
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The plugins' page costs 80 MB or more as soon as it starts. When every enabled plugin only draws
/// (code blocks, sections, base views, commands), the vault opens without it, and the first block,
/// command, ribbon action or settings page that needs a plugin starts it. What each plugin does is
/// learnt while it runs and kept across launches (`CommunityPluginStartRecord`).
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

    func testANoteUsesTheWaitingPluginsThroughItsBlocksOrItsInlineQueries() {
        let languages: Set<String> = ["dataview", "greeting"]
        let prefixes = ["=", "$="]
        XCTAssertTrue(CommunityPluginStartRecord.noteUsesWaitingPlugins("Intro\n```dataview\nLIST\n```\n", languages: languages, inlineQueryPrefixes: []))
        XCTAssertTrue(CommunityPluginStartRecord.noteUsesWaitingPlugins("> ~~~Greeting {.wide}\n> world\n> ~~~\n", languages: languages, inlineQueryPrefixes: []))
        XCTAssertTrue(CommunityPluginStartRecord.noteUsesWaitingPlugins("Total: `= this.count`\n", languages: [], inlineQueryPrefixes: prefixes))
        XCTAssertTrue(CommunityPluginStartRecord.noteUsesWaitingPlugins("Total: `$= dv.pages().length`\n", languages: [], inlineQueryPrefixes: prefixes))
        XCTAssertFalse(CommunityPluginStartRecord.noteUsesWaitingPlugins("```swift\nlet a = 1\n```\n`code`\n", languages: languages, inlineQueryPrefixes: prefixes))
        XCTAssertFalse(CommunityPluginStartRecord.noteUsesWaitingPlugins("Total: `= this.count`\n", languages: languages, inlineQueryPrefixes: []))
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
            record.plugins["indexer"]?.activities == ["listens:vault:modify"] && record.plugins["indexer"]?.codeBlockLanguages == ["count"]
        }

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertTrue(host.isWaitingForFirstUse, "Listening to the vault alone does not start a plugin with the vault.")
        // Another app (or Graphite's editor) changes a note while the plugin waits.
        try Data("Changed.\n".utf8).write(to: vault.appendingPathComponent("Other.md"))

        await host.startForFirstUse() // as the first block the plugin draws would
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
        try await waitUntil("the plugin saved its settings again") {
            (try? await self.testBed.evaluate("return window.savedSettings === true;", in: workspace.communityPlugins)) as? Bool == true
        }

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertTrue(host.isWaitingForFirstUse, "The same settings, written again, are the plugin already seen.")
    }

    func testAPluginWhoseSettingsChangedStartsWhenTheVaultOpensAndIsLearntAgain() async throws {
        let vault = try testBed.makeVault(plugins: [Self.settingsPlugin], files: ["Note.md": "```prefix\n```\n"])
        try Data(Self.savedSettings.utf8).write(to: vault.appendingPathComponent(".obsidian/plugins/saver/data.json"))
        let workspace = try await runOnce(vault, plugins: [Self.settingsPlugin]) { record in record.plugins["saver"] != nil }
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let earlierFingerprint = try XCTUnwrap(workspace.communityPlugins.startRecord(for: vaultIdentifier).plugins["saver"]?.fingerprint)
        // The person (or another device) changes the plugin's settings, which may make it do more.
        try Data("{\n  \"prefix\": \"?\"\n}".utf8).write(to: vault.appendingPathComponent(".obsidian/plugins/saver/data.json"))

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertFalse(host.isWaitingForFirstUse, "A plugin's new settings may make it do more than it did.")
        try await waitUntil("the plugin starts with the vault and is recorded again", timeoutSeconds: 30) {
            host.loadStates["saver"] == .loaded && host.startRecord(for: vaultIdentifier).plugins["saver"]?.fingerprint != earlierFingerprint
        }
    }

    func testAPluginSeenFollowingOpenedNotesStartsTheVaultsPluginsWhenItOpens() async throws {
        let plugins = [Self.drawingPlugin, Self.listeningPlugin]
        let vault = try testBed.makeVault(plugins: plugins, files: ["Note.md": Self.note])
        let workspace = try await runOnce(vault, plugins: plugins) { record in
            record.plugins["follower"]?.activities.contains("listens:workspace:file-open") == true && record.plugins["greeter"] != nil
        }

        let host = try await reopen(vault, in: workspace, pluginCount: 2)
        XCTAssertFalse(host.isWaitingForFirstUse)
        try await waitUntil("both plugins start with the vault", timeoutSeconds: 30) {
            host.loadStates["greeter"] == .loaded && host.loadStates["follower"] == .loaded
        }
    }

    func testAPluginSeenWritingANoteStartsWhenTheVaultOpens() async throws {
        let vault = try testBed.makeVault(plugins: [Self.writingPlugin])
        let workspace = try await runOnce(vault, plugins: [Self.writingPlugin]) { record in record.plugins["writer"]?.activities.contains("writes") == true }

        let host = try await reopen(vault, in: workspace, pluginCount: 1)
        XCTAssertFalse(host.isWaitingForFirstUse)
        try await waitUntil("the plugin starts with the vault", timeoutSeconds: 30) { host.loadStates["writer"] == .loaded }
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
        XCTAssertTrue(CommunityPluginStartRecord.waitsForFirstUse([]))
        XCTAssertTrue(CommunityPluginStartRecord.waitsForFirstUse(["listens:vault:modify", "listens:metadataCache:resolved",
                                                                   "listens:workspace:layout-change"]))
        XCTAssertFalse(CommunityPluginStartRecord.waitsForFirstUse(["listens:workspace:file-open"]))
        XCTAssertFalse(CommunityPluginStartRecord.waitsForFirstUse(["listens:workspace:editor-menu"]))
        XCTAssertFalse(CommunityPluginStartRecord.waitsForFirstUse(["writes"]))
        XCTAssertFalse(CommunityPluginStartRecord.waitsForFirstUse(["suggests"]))
        XCTAssertFalse(CommunityPluginStartRecord.waitsForFirstUse(["showsFiles"]))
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
