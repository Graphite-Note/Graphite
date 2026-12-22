/**
 * File: MathSnippetLibraryTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The vault's math snippets: when they are read, that a change on disk is followed, what Settings writes, and
 *              that nothing is read or made while the core plugin is off.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
@testable import GraphiteCore
import GraphiteTestSupport
import XCTest
@testable import GraphiteUI

@MainActor
final class MathSnippetLibraryTests: XCTestCase {
    private static let relativePath = MathSnippetSettings.relativePath

    private func makeLibrary(_ files: [String: String]) throws -> (library: MathSnippetLibrary, root: URL) {
        let root = try TemporaryVault.make(files: files, for: self).root
        let store = VaultStore(root: root)
        return (MathSnippetLibrary(store: { store }), root)
    }

    private static func data(_ snippets: String, _ more: String = "") -> String {
        "{\n  \"snippets\": \(ApplicationConfigurationObject.jsonText(for: snippets))\(more)\n}"
    }

    private static let oneSnippet = data(#"[{trigger: "aa", replacement: "\\alpha", options: "mA"}]"#)

    func testAVaultWithoutThePluginHasLaTeXSuitesSnippetsAndNothingIsWritten() async throws {
        let (library, root) = try makeLibrary(["Note.md": "text"])
        XCTAssertNil(library.engine)
        await library.readNow()
        XCTAssertGreaterThan(try XCTUnwrap(library.contents).collection.snippetCount, 190)
        XCTAssertEqual(library.contents?.files.hasSettingsFile, false)
        XCTAssertEqual(library.problems, [])
        XCTAssertFalse(library.hasJavaScriptContext)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(".obsidian").path), "Reading makes no file.")
    }

    func testTheVaultsOwnSnippetsAreReadAndFollowedWhenTheFileChanges() async throws {
        let (library, root) = try makeLibrary([Self.relativePath: Self.oneSnippet])
        await library.readNow()
        XCTAssertEqual(library.contents?.collection.snippetCount, 1)

        let two = Self.data(#"[{trigger: "aa", replacement: "\\alpha", options: "mA"}, {trigger: "bb", replacement: "\\beta", options: "mA"}, {trigger: "cc"}]"#)
        try Data(two.utf8).write(to: root.appendingPathComponent(Self.relativePath))
        await library.readNow()
        XCTAssertEqual(library.contents?.collection.snippetCount, 2)
        XCTAssertEqual(library.problems.map(\.name), ["cc"])
    }

    func testAnUnreadableFileIsReportedAndLeftAlone() async throws {
        let (library, root) = try makeLibrary([Self.relativePath: "{not json"])
        await library.readNow()
        XCTAssertNil(library.contents)
        XCTAssertNotNil(library.failureMessage)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(Self.relativePath), encoding: .utf8), "{not json")
    }

    func testSnippetsAndVariablesAreReadFromTheFilesTheSettingsName() async throws {
        let more = #", "loadSnippetsFromFile": true, "snippetsFileLocation": "Snippets", "loadSnippetVariablesFromFile": true, "snippetVariablesFileLocation": "variables.js""#
        let (library, root) = try makeLibrary([
            Self.relativePath: Self.data("[]", more),
            "Snippets/one.js": #"[{trigger: "aa", replacement: "1", options: "mA"}]"#,
            "Snippets/more/two.js": #"export default [{trigger: /(${LETTER})2/, replacement: "[[0]]^2", options: "mA"}]"#,
            "variables.js": #"({"${LETTER}": "x|y"})"#
        ])
        await library.readNow()
        XCTAssertEqual(library.contents?.collection.snippetCount, 2)
        XCTAssertEqual(library.problems, [])

        try FileManager.default.removeItem(at: root.appendingPathComponent("Snippets"))
        await library.readNow()
        XCTAssertEqual(library.contents?.collection.snippetCount, 0)
        XCTAssertEqual(library.problems, [MathSnippetProblem(name: "Snippets", line: nil, reason: .fileNotFound)])
    }

    func testAChangeInSettingsMakesTheFileWithOnlyThatChange() async throws {
        let (library, root) = try makeLibrary(["Note.md": "text"])
        await library.readNow()
        await library.change { settings in settings[.tabsOut] = false }
        XCTAssertEqual(library.contents?.files.settings[.tabsOut], false)
        XCTAssertNil(library.failureMessage)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(Self.relativePath), encoding: .utf8), "{\n  \"taboutEnabled\": false\n}")
        await library.change { settings in settings[.snippets] = "[]" }
        XCTAssertEqual(library.contents?.collection.snippetCount, 0)
        XCTAssertEqual(library.contents?.files.hasSettingsFile, true)
    }

    func testAFolderWithSettingsAloneIsNoPluginThatCannotBeRead() async throws {
        let (_, root) = try makeLibrary([Self.relativePath: Self.oneSnippet])
        let inventory = try await VaultStore(root: root).installedCommunityPlugins()
        XCTAssertEqual(inventory.plugins.count, 0)
        XCTAssertEqual(inventory.unreadableFolders.count, 0)
    }

    func testObsidiansListTellsWhetherLaTeXSuiteIsOn() async throws {
        let (with, _) = try makeLibrary([".obsidian/community-plugins.json": #"["dataview", "obsidian-latex-suite"]"#])
        let (without, _) = try makeLibrary([".obsidian/community-plugins.json": #"["dataview"]"#])
        let isOnWith = await with.usesLaTeXSuiteInObsidian(), isOnWithout = await without.usesLaTeXSuiteInObsidian()
        XCTAssertTrue(isOnWith)
        XCTAssertFalse(isOnWithout)
    }

    func testPausedSnippetsAnswerNoKey() async throws {
        let (library, _) = try makeLibrary([Self.relativePath: Self.oneSnippet])
        await library.readNow()
        XCTAssertNotNil(library.engine)
        library.isPaused = true
        XCTAssertNil(library.engine)
    }

    /// Decision 2: off by default, and then nothing is read, however the vault is set up.
    func testWithTheCorePluginOffNothingIsRead() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        let root = try TemporaryVault.make(files: [Self.relativePath: Self.oneSnippet, "Note.md": "$a$"], for: self).root
        try await workspace.openFolderAsVault(root)
        XCTAssertNotNil(workspace.store)
        XCTAssertFalse(workspace.preferences.isEnabled(.mathSnippets))
        workspace.readMathSnippetsIfChanged()
        XCTAssertNil(workspace.mathSnippets.contents)
        XCTAssertFalse(workspace.mathSnippets.hasJavaScriptContext)
        XCTAssertEqual(workspace.mathSnippetCommands.count, 0)

        workspace.setCorePluginEnabled(.mathSnippets, true)
        await workspace.mathSnippets.readNow()
        XCTAssertEqual(workspace.mathSnippets.contents?.collection.snippetCount, 1)
        XCTAssertEqual(workspace.mathSnippetCommands.count, 1)

        workspace.setCorePluginEnabled(.mathSnippets, false)
        XCTAssertNil(workspace.mathSnippets.contents)
    }
}
