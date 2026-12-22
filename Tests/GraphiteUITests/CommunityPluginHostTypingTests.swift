/**
 * File: CommunityPluginHostTypingTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: CommunityPluginHost telling plugins about typing in the focused note.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 04/11/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// `CommunityPluginHost` telling plugins about typing in the focused note: the changes reach
/// plugins in order, the suggestions of the latest change are the ones shown, and a note too
/// long to send at every keystroke is not sent.
@MainActor
final class CommunityPluginHostTypingTests: XCTestCase {
    private let testBed = CommunityPluginHostTestBed()

    override func tearDown() async throws {
        await testBed.tearDown()
    }

    private static let stampingPluginSource = """
    'use strict';
    const { Plugin } = require('obsidian');
    module.exports = class StampingPlugin extends Plugin {
        onload() {
            this.addCommand({ id: 'stamp', name: 'Stamp', callback: async () => {
                const file = this.app.workspace.getActiveFile();
                await this.app.fileManager.processFrontMatter(file, (properties) => { properties.status = 'done'; });
            } });
        }
    };
    """

    /// A command that writes the note's file, run right after typing, left the typed text in conflict with it (HUNT-606).
    func testACommandThatWritesTheNotesFileTakesInWhatWasJustTyped() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("stamper", Self.stampingPluginSource)])
        let notePath = try VaultPath("Note.md")
        await workspace.open(notePath)
        let session = try XCTUnwrap(workspace.openMarkdownSession(at: notePath))
        session.text = "Note.\nTyped just now.\n"

        try await testBed.runCommand("stamp", of: "stamper", in: workspace)

        let file = try XCTUnwrap(workspace.folderAccess).root.appendingPathComponent("Note.md")
        try await waitUntil("the file has the property and the typed line") {
            let text = try String(contentsOf: file, encoding: .utf8)
            return text.contains("status: done") && text.contains("Typed just now.")
        }
        XCTAssertFalse(session.hasExternalConflict)
    }

    private static let backgroundStampingPluginSource = """
    'use strict';
    const { Plugin } = require('obsidian');
    module.exports = class BackgroundStampingPlugin extends Plugin {
        onload() {
            window.stamp = async (status) => {
                const file = this.app.vault.getAbstractFileByPath('Note.md');
                await this.app.fileManager.processFrontMatter(file, (properties) => { properties.status = status; });
            };
        }
    };
    """

    /// A plugin that writes the note by itself, as one keeping a "modified" property does after each save: its write came
    /// under text not saved yet, or showed only half a second later, and typing meanwhile stopped the note's saving.
    func testAPluginsOwnWriteTakesInTypedTextAndShowsBeforeTheNextKeystroke() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("background-stamper", Self.backgroundStampingPluginSource)])
        let host = workspace.communityPlugins
        let notePath = try VaultPath("Note.md")
        await workspace.open(notePath)
        let session = try XCTUnwrap(workspace.openMarkdownSession(at: notePath))
        session.text = "Note.\nTyped just now.\n"

        _ = try await testBed.evaluate("await window.stamp('first'); return null;", in: host)

        XCTAssertTrue(session.text.contains("status: first"), "The tab shows the write once the plugin has made it.")
        XCTAssertTrue(session.text.contains("Typed just now."))
        session.text += "Typed after it.\n"
        try await session.save()
        XCTAssertFalse(session.hasExternalConflict)
        let file = try XCTUnwrap(workspace.folderAccess).root.appendingPathComponent("Note.md")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), session.text)
    }

    private static let stampingAndTypingPluginSource = """
    'use strict';
    const { Plugin, MarkdownView } = require('obsidian');
    module.exports = class StampingAndTypingPlugin extends Plugin {
        onload() {
            this.addCommand({ id: 'stamp-and-type', name: 'Stamp and type', callback: async () => {
                const { editor, file } = this.app.workspace.getActiveViewOfType(MarkdownView);
                await this.app.fileManager.processFrontMatter(file, (properties) => { properties.status = 'done'; });
                editor.replaceRange('Added.\\n', { line: editor.lastLine(), ch: 0 });
            } });
        }
    };
    """

    /// A command that writes the note's file and goes on in its editor: the editor had the text from before the write,
    /// and its change was refused.
    func testACommandGoesOnInTheEditorAfterItWroteTheNotesFile() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("stamping-typist", Self.stampingAndTypingPluginSource)])
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)

        try await testBed.runCommand("stamp-and-type", of: "stamping-typist", in: workspace)

        try await waitUntil("the note has the property and the added line") { session.text.contains("Added.") }
        XCTAssertEqual(session.text, "---\nstatus: done\n---\nNote.\nAdded.\n")
        XCTAssertFalse(session.hasExternalConflict)
    }

    /// Suggests the first line of the note followed by "!". The answer for the line "one" waits
    /// until the test releases it, and every question and answer is recorded in order.
    private static let suggestingPluginSource = """
    'use strict';
    const { Plugin, EditorSuggest } = require('obsidian');
    class FirstLineSuggest extends EditorSuggest {
        onTrigger(cursor, editor) {
            const line = editor.getLine(0);
            return { start: { line: 0, ch: 0 }, end: { line: 0, ch: line.length }, query: line };
        }
        async getSuggestions(context) {
            window.suggestionLog.push('asked:' + context.query);
            if (context.query === 'one') await new Promise((resolve) => { window.releaseFirstAnswer = resolve; });
            window.suggestionLog.push('answered:' + context.query);
            return [context.query + '!'];
        }
        renderSuggestion(value, element) { element.setText(value); }
        selectSuggestion(value) {}
    }
    module.exports = class SuggestingPlugin extends Plugin {
        onload() {
            window.suggestionLog = [];
            this.registerEditorSuggest(new FirstLineSuggest(this.app));
        }
    };
    """

    private static let listeningPluginSource = """
    'use strict';
    const { Plugin } = require('obsidian');
    module.exports = class ListeningPlugin extends Plugin {
        onload() { this.registerEvent(this.app.workspace.on('editor-change', () => {})); }
    };
    """

    private static let recordingPluginSource = """
    'use strict';
    const { Plugin } = require('obsidian');
    module.exports = class RecordingPlugin extends Plugin {
        onload() { this.registerEvent(this.app.workspace.on('editor-change', (editor) => { window.lastHeardNote = editor.getValue(); })); }
    };
    """

    func testSuggestionsReturnOnlyForTheLatestChangeAndThePluginIsAskedInTheOrderTheChangesWereMade() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("suggesting-plugin", Self.suggestingPluginSource)])
        let host = workspace.communityPlugins
        try await waitUntil("the plugin's suggestions are known") { host.hasEditorSuggestions }
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)

        session.text = "one"
        let firstRevision = try XCTUnwrap(host.editorDidChange(in: session))
        session.text = "two"
        let secondRevision = try XCTUnwrap(host.editorDidChange(in: session))
        XCTAssertEqual(secondRevision, firstRevision + 1)

        try await waitForLog(containing: "asked:one", in: host)
        let logWhileFirstWaits = try await suggestionLog(in: host)
        XCTAssertEqual(logWhileFirstWaits, ["asked:one"], "The second change is sent after the first one's answer.")

        _ = try await testBed.evaluate("window.releaseFirstAnswer(); return null;", in: host)
        let latestItems = await host.suggestionItems(forRevision: secondRevision)
        let staleItems = await host.suggestionItems(forRevision: firstRevision)

        XCTAssertEqual(latestItems.map(\.title), ["two!"])
        XCTAssertEqual(staleItems.map(\.title), [], "Once a newer change was sent, an older change's suggestions are dropped.")
        let finalLog = try await suggestionLog(in: host)
        XCTAssertEqual(finalLog, ["asked:one", "answered:one", "asked:two", "answered:two"])
    }

    func testANoteLongerThan512KiUTF16UnitsIsNotSentToPlugins() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("listening-plugin", Self.listeningPluginSource)])
        let host = workspace.communityPlugins
        try await waitUntil("the plugin's listener is known") { host.hasEditorChangeListeners }
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        XCTAssertEqual(CommunityPluginHost.maximumTypingNoteLength, 524_288)

        // An emoji is two UTF-16 units, so these fill the limit exactly.
        session.text = String(repeating: "😀", count: 262_144)
        let revisionBefore = host.lastTypingRevision
        _ = host.editorDidChange(in: session)
        XCTAssertEqual(host.lastTypingRevision, revisionBefore + 1, "A note of exactly the limit is sent.")
        _ = await host.typingRequest?.answer.value

        session.text += "x"
        _ = host.editorDidChange(in: session)
        XCTAssertEqual(host.lastTypingRevision, revisionBefore + 1, "One unit more is not sent, and takes no revision.")
    }

    func testAKeystrokeInALongNoteSendsOnlyTheChangeAndThePluginHearsTheWholeNote() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("listening-plugin", Self.recordingPluginSource)])
        let host = workspace.communityPlugins
        try await waitUntil("the plugin's listener is known") { host.hasEditorChangeListeners }
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        let longText = String(repeating: "A line of a long note, über Rechnerarchitektur.\n", count: 8_000)
        session.text = longText
        host.activeDocumentDidChange()
        // The note as the page has it, then one letter.
        _ = try await testBed.evaluate("return null;", in: host)
        session.text = longText + "x"

        let message = host.typingMessage(revision: 1, wantsSuggestions: false, sendsOnlyChange: true)
        let messageSize = try JSONSerialization.data(withJSONObject: message).count
        XCTAssertLessThan(messageSize, 1_024, "Before this fix each keystroke sent the whole note, here \(longText.utf8.count) bytes.")

        // The real path: the plugin hears the note as it is after each keystroke.
        session.text = longText + "xy"
        _ = host.editorDidChange(in: session)
        _ = await host.typingRequest?.answer.value
        session.text = longText + "xyz"
        _ = host.editorDidChange(in: session)
        _ = await host.typingRequest?.answer.value
        let lastHeard = try await testBed.evaluate("return window.lastHeardNote;", in: host) as? String
        XCTAssertEqual(lastHeard, longText + "xyz")
    }

    // MARK: Helpers

    private func suggestionLog(in host: CommunityPluginHost) async throws -> [String] {
        try await testBed.evaluate("return window.suggestionLog;", in: host) as? [String] ?? []
    }

    private func waitForLog(containing entry: String, in host: CommunityPluginHost) async throws {
        let deadline = Date.now.addingTimeInterval(10)
        while Date.now < deadline {
            if try await suggestionLog(in: host).contains(entry) { return }
            await Task.yield()
        }
        XCTFail("The plugin was never asked: \(entry).")
    }
}
