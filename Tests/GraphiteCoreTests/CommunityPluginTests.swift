/**
 * File: CommunityPluginTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Plugin lists, manifests, inventory and the vault bridge's answers.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.12
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

/// Obsidian community plugin packages in a vault, and the bridge the plugin runtime's file
/// operations go through. The bridge follows the same contract as the Node tests' host
/// (`Tests/CommunityPluginRuntimeTests/support/test-vault-host.js`).
final class CommunityPluginTests: XCTestCase {
    private var vault: URL!

    override func setUpWithError() throws {
        vault = try TemporaryVault.make(prefix: "PluginVault", for: self).root
    }

    private func write(_ text: String, to relativePath: String) throws {
        try write(Data(text.utf8), to: relativePath)
    }

    private func write(_ data: Data, to relativePath: String) throws {
        let location = vault.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: location)
    }

    private func read(_ relativePath: String) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private let sampleManifest = """
    {"id": "sample", "name": "Sample", "version": "1.2.0", "minAppVersion": "1.0.0", "description": "A sample.", "author": "Someone", "fundingUrl": "https://example.com"}
    """

    // MARK: Manifests

    func testManifestKeepsItsBytesAndReadsObsidianKeys() throws {
        let manifest = try CommunityPluginManifest(manifestData: Data(sampleManifest.utf8))
        XCTAssertEqual(manifest.identifier, "sample")
        XCTAssertEqual(manifest.name, "Sample")
        XCTAssertEqual(manifest.version, "1.2.0")
        XCTAssertEqual(manifest.minimumApplicationVersion, "1.0.0")
        XCTAssertFalse(manifest.isDesktopOnly)
        XCTAssertEqual(manifest.manifestData, Data(sampleManifest.utf8), "Keys Graphite does not read, such as fundingUrl, reach the runtime unchanged.")
    }

    func testManifestRefusesIdentifiersThatAreNotOneFolderName() throws {
        for identifier in ["", "../escape", "a/b", ".hidden", "..", "with\nbreak"] {
            let manifestData = try JSONSerialization.data(withJSONObject: ["id": identifier, "name": "X"])
            XCTAssertThrowsError(try CommunityPluginManifest(manifestData: manifestData), identifier)
        }
        XCTAssertThrowsError(try CommunityPluginManifest(manifestData: Data("[1, 2]".utf8)))
    }

    func testVersionNumbersCompareByPart() {
        XCTAssertEqual(ObsidianVersionNumber.compare("1.4.10", "1.4.9"), .orderedDescending)
        XCTAssertEqual(ObsidianVersionNumber.compare("1.4", "1.4.0"), .orderedSame)
        XCTAssertEqual(ObsidianVersionNumber.compare("0.15.9", "1.0.0"), .orderedAscending)
    }

    // MARK: community-plugins.json

    func testListIsWrittenAsObsidianWritesIt() throws {
        var list = try CommunityPluginList(configurationData: Data("[\"dataview\", 3, \"templater-obsidian\"]".utf8))
        XCTAssertEqual(list.enabledIdentifiers, ["dataview", "templater-obsidian"])
        list.setEnabled("calendar", true)
        list.setEnabled("dataview", false)
        list.setEnabled("calendar", true)
        XCTAssertEqual(String(decoding: try list.configurationData(), as: UTF8.self), "[\n  \"templater-obsidian\",\n  \"calendar\"\n]")
        XCTAssertEqual(String(decoding: try CommunityPluginList().configurationData(), as: UTF8.self), "[]")
        XCTAssertEqual(try CommunityPluginList(configurationData: Data(" \n".utf8)).enabledIdentifiers, [])
        XCTAssertThrowsError(try CommunityPluginList(configurationData: Data("{\"dataview\": true}".utf8)))
    }

    func testGraphiteFollowsObsidiansListUntilItSwitchesAPluginThenNeverWritesIt() async throws {
        let store = VaultStore(root: vault)
        try await store.updateCommunityPluginList { list in list.setEnabled("nothing", false) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent(".obsidian/community-plugins.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent(".graphite/community-plugins.json").path), "No file for a change that changes nothing.")

        let obsidianList = "[\n  \"dataview\",\n  \"course-timetable-bases\"\n]"
        try write(obsidianList, to: ".obsidian/community-plugins.json")
        let followed = try await store.communityPluginList()
        XCTAssertEqual(followed.enabledIdentifiers, ["dataview", "course-timetable-bases"], "Without its own list, Graphite runs Obsidian's.")
        try await store.updateCommunityPluginList { list in list.setEnabled("course-timetable-bases", true) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent(".graphite/community-plugins.json").path), "Turning on a plugin already on changes nothing.")

        let updated = try await store.updateCommunityPluginList { list in list.setEnabled("dataview", false) }
        XCTAssertEqual(updated.enabledIdentifiers, ["course-timetable-bases"])
        XCTAssertEqual(try read(".graphite/community-plugins.json"), "[\n  \"course-timetable-bases\"\n]", "The first switch starts Graphite's list from Obsidian's.")
        XCTAssertEqual(try read(".obsidian/community-plugins.json"), obsidianList, "Obsidian's list is left byte for byte.")
    }

    func testPluginsGraphiteDoesItselfStayOffInGraphiteUntilSwitchedOnThere() async throws {
        let store = VaultStore(root: vault)
        let obsidianList = "[\n  \"omnisearch\",\n  \"maps\",\n  \"obsidian-latex-suite\",\n  \"colors\",\n  \"dataview\",\n  \"course-timetable-bases\"\n]"
        try write(obsidianList, to: ".obsidian/community-plugins.json")
        let followed = try await store.communityPluginList()
        XCTAssertEqual(followed.enabledIdentifiers, ["dataview", "course-timetable-bases"],
                       "Search, map views, colored text and Obsidian's editor extensions are Graphite's own, so it does not run those plugins.")

        try await store.updateCommunityPluginList { list in list.setEnabled("omnisearch", false) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent(".graphite/community-plugins.json").path),
                       "Switching off a plugin Graphite does not run changes nothing.")

        let updated = try await store.updateCommunityPluginList { list in list.setEnabled("omnisearch", true) }
        XCTAssertEqual(updated.enabledIdentifiers, ["dataview", "course-timetable-bases", "omnisearch"], "Switched on in Graphite, it runs.")
        XCTAssertEqual(try read(".graphite/community-plugins.json"), "[\n  \"dataview\",\n  \"course-timetable-bases\",\n  \"omnisearch\"\n]")
        XCTAssertEqual(try read(".obsidian/community-plugins.json"), obsidianList, "Obsidian's list is left byte for byte.")
        let readAgain = try await store.communityPluginList()
        XCTAssertTrue(readAgain.isEnabled("omnisearch"), "Graphite's own list is taken as written.")
    }

    func testObsidiansLaterChangesDoNotReachGraphitesList() async throws {
        let store = VaultStore(root: vault)
        try write("[\n  \"dataview\"\n]", to: ".obsidian/community-plugins.json")
        try await store.updateCommunityPluginList { list in list.setEnabled("course-timetable-bases", true) }
        let afterFirstSwitch = try await store.communityPluginList()
        XCTAssertEqual(afterFirstSwitch.enabledIdentifiers, ["dataview", "course-timetable-bases"])

        try write("[\n  \"omnisearch\"\n]", to: ".obsidian/community-plugins.json")
        let afterObsidianChanged = try await store.communityPluginList()
        XCTAssertEqual(afterObsidianChanged.enabledIdentifiers, ["dataview", "course-timetable-bases"], "Obsidian's later changes stay Obsidian's.")
        let updated = try await store.updateCommunityPluginList { list in list.setEnabled("dataview", false) }
        XCTAssertEqual(updated.enabledIdentifiers, ["course-timetable-bases"])
        XCTAssertEqual(try read(".obsidian/community-plugins.json"), "[\n  \"omnisearch\"\n]")
    }

    func testAnUnreadableGraphiteListIsReportedNotTakenAsEmpty() async throws {
        let store = VaultStore(root: vault)
        try write("[\n  \"dataview\"\n]", to: ".obsidian/community-plugins.json")
        try write("{\"dataview\": true}", to: ".graphite/community-plugins.json")
        do {
            _ = try await store.communityPluginList()
            XCTFail("An unreadable list must not read as Obsidian's or as empty.")
        } catch GraphiteError.invalidFile(let explanation) {
            XCTAssertTrue(explanation.contains(".graphite/community-plugins.json"), explanation)
        }
        do {
            try await store.updateCommunityPluginList { list in list.setEnabled("dataview", false) }
            XCTFail("A switch must not replace an unreadable list.")
        } catch GraphiteError.invalidFile {}
        XCTAssertEqual(try read(".graphite/community-plugins.json"), "{\"dataview\": true}")
        XCTAssertEqual(try read(".obsidian/community-plugins.json"), "[\n  \"dataview\"\n]")
    }

    // MARK: Installed plugins

    func testInstalledPluginsAreListedWithWhatTheyNeed() async throws {
        try write(sampleManifest, to: ".obsidian/plugins/sample/manifest.json")
        try write("var obsidian = require(\"obsidian\"); var view = require('@codemirror/view'); var modes = require('@codemirror/legacy-modes/mode/javascript'); if (desktop) require(\"fs\"); require(\"./local\");",
                  to: ".obsidian/plugins/sample/main.js")
        try write("{\"id\": \"desk\", \"name\": \"Desk\", \"isDesktopOnly\": true, \"minAppVersion\": \"9.0.0\"}", to: ".obsidian/plugins/desk/manifest.json")
        try write("not json", to: ".obsidian/plugins/broken/manifest.json")
        let listed = try await VaultStore(root: vault).installedCommunityPlugins()
        XCTAssertEqual(listed.plugins.first { plugin in plugin.id == "sample" }?.compatibility.missingModules, [], "Listing plugins does not read their code.")
        let inventory = await CommunityPluginModuleScanner().inventory(listed, root: vault, isReadingCode: true)
        XCTAssertEqual(inventory.plugins.map(\.id), ["desk", "sample"])
        let sample = try XCTUnwrap(inventory.plugins.first { plugin in plugin.id == "sample" })
        XCTAssertTrue(sample.compatibility.canLoad)
        // The runtime provides the CodeMirror modules Obsidian gives plugins, such as
        // @codemirror/view; only the parts Obsidian does not provide are missing.
        XCTAssertEqual(sample.compatibility.missingModules, [
            .init(name: "@codemirror/legacy-modes/mode/javascript", kind: .codeMirror), .init(name: "fs", kind: .desktopOnly),
        ])
        let desk = try XCTUnwrap(inventory.plugins.first { plugin in plugin.id == "desk" })
        XCTAssertEqual(desk.compatibility.blockers, [.desktopOnly, .needsNewerApi(required: "9.0.0"), .missingMainScript])
        XCTAssertEqual(inventory.unreadableFolders.map(\.folder.name), ["broken"])
        let package = try await VaultStore(root: vault).communityPluginPackage(for: sample)
        XCTAssertTrue(package.mainScript.hasPrefix("var obsidian"))
        XCTAssertEqual(package.styles, "")
    }

    func testAPluginInSeveralFoldersIsListedOnceFromTheFolderWithItsName() async throws {
        // A copy a person or iCloud left beside the plugin's folder: both were loaded, and the last one ran.
        for folderName in ["another copy", "sample", "sample 2"] {
            try write(sampleManifest, to: ".obsidian/plugins/\(folderName)/manifest.json")
            try write("module.exports = {};", to: ".obsidian/plugins/\(folderName)/main.js")
        }
        let listed = try await VaultStore(root: vault).installedCommunityPlugins()
        XCTAssertEqual(listed.plugins.map(\.folder.name), ["sample"])
        XCTAssertEqual(listed.unreadableFolders.map(\.folder.name), ["another copy", "sample 2"])
        XCTAssertEqual(Set(listed.unreadableFolders.map(\.reason)), ["This folder holds the same plugin as “sample”, which is the one used."])

        try FileManager.default.removeItem(at: vault.appendingPathComponent(".obsidian/plugins/sample"))
        let listedWithoutIt = try await VaultStore(root: vault).installedCommunityPlugins()
        XCTAssertEqual(listedWithoutIt.plugins.map(\.folder.name), ["sample 2"], "Without a folder of its name, the last one is used.")
    }

    func testPluginFoldersMacOSMarksHiddenAreListedAsObsidianListsThem() async throws {
        // HUNT-322: in the real iCloud vault everything inside `.obsidian` has the hidden
        // mark (`UF_HIDDEN`), and Graphite listed no plugin at all.
        try write(sampleManifest, to: ".obsidian/plugins/sample/manifest.json")
        try write("module.exports = {};", to: ".obsidian/plugins/sample/main.js")
        try write(sampleManifest, to: ".obsidian/plugins/.cache/manifest.json")
        for relativePath in [".obsidian/plugins", ".obsidian/plugins/sample", ".obsidian/plugins/sample/manifest.json", ".obsidian/plugins/sample/main.js"] {
            var location = vault.appendingPathComponent(relativePath)
            var values = URLResourceValues()
            values.isHidden = true
            try location.setResourceValues(values)
            XCTAssertEqual(try location.resourceValues(forKeys: [.isHiddenKey]).isHidden, true, "The fixture carries the mark.")
        }
        let listed = try await VaultStore(root: vault).installedCommunityPlugins()
        XCTAssertEqual(listed.plugins.map(\.id), ["sample"], "A folder whose name starts with a dot stays out, as in Obsidian; the mark does not matter.")
        XCTAssertTrue(listed.unreadableFolders.isEmpty)
    }

    // MARK: The vault bridge

    private func bridge() -> CommunityPluginVaultBridge {
        CommunityPluginVaultBridge(store: VaultStore(root: vault)) { .vaultTrash }
    }

    private func respond(_ message: [String: Any]) async throws -> [String: Any] {
        let data = try JSONSerialization.data(withJSONObject: message)
        let answer = await bridge().respond(to: data)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: answer) as? [String: Any])
    }

    private func failureKind(_ answer: [String: Any]) -> String? {
        (answer["failure"] as? [String: Any])?["kind"] as? String
    }

    func testListsTheVaultWithoutHiddenItems() async throws {
        try write("a", to: "Note.md")
        try write("b", to: "Course/Lecture.md")
        try write("{}", to: ".obsidian/app.json")
        let answer = try await respond(["operation": "vault.list"])
        let encodedEntries = try XCTUnwrap(answer["encodedEntries"] as? String, "The list crosses into the web view as one text.")
        let columns = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(encodedEntries.utf8)) as? [String: Any])
        let paths = try XCTUnwrap(columns["paths"] as? [String])
        let isFolder = try XCTUnwrap(columns["isFolder"] as? [Int])
        XCTAssertEqual(paths.sorted(), ["Course", "Course/Lecture.md", "Note.md"])
        XCTAssertEqual(isFolder[try XCTUnwrap(paths.firstIndex(of: "Course"))], 1)
        XCTAssertEqual(isFolder[try XCTUnwrap(paths.firstIndex(of: "Note.md"))], 0)
        XCTAssertEqual((columns["sizes"] as? [Int])?[try XCTUnwrap(paths.firstIndex(of: "Note.md"))], 1)
        XCTAssertEqual(answer["isTruncated"] as? Bool, false)
        let folder = try await respond(["operation": "vault.listFolder", "path": ".obsidian"])
        XCTAssertEqual(folder["files"] as? [String], [".obsidian/app.json"])
    }

    func testReadsTextWithoutTheByteOrderMarkAndKeepsItWhenWriting() async throws {
        try write(Data([0xEF, 0xBB, 0xBF]) + Data("text".utf8), to: "Marked.md")
        let readAnswer = try await respond(["operation": "vault.read", "path": "Marked.md", "encoding": "text"])
        XCTAssertEqual(readAnswer["text"] as? String, "text")
        let revision = try XCTUnwrap(readAnswer["revision"] as? [String: Any])
        let writeAnswer = try await respond(["operation": "vault.write", "path": "Marked.md", "text": "new", "expectation": ["kind": "revision", "revision": revision] as [String: Any]])
        XCTAssertNil(writeAnswer["failure"])
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Marked.md")), Data([0xEF, 0xBB, 0xBF]) + Data("new".utf8))
    }

    func testAWriteBasedOnAStaleReadIsRefused() async throws {
        try write("original", to: "Note.md")
        let readAnswer = try await respond(["operation": "vault.read", "path": "Note.md", "encoding": "text"])
        let revision = try XCTUnwrap(readAnswer["revision"] as? [String: Any])
        try write("changed in another app", to: "Note.md")
        let writeAnswer = try await respond(["operation": "vault.write", "path": "Note.md", "text": "plugin", "expectation": ["kind": "revision", "revision": revision] as [String: Any]])
        XCTAssertEqual(failureKind(writeAnswer), "conflict")
        XCTAssertEqual(try read("Note.md"), "changed in another app")
        let createAnswer = try await respond(["operation": "vault.write", "path": "Note.md", "text": "again", "expectation": ["kind": "absent"]])
        XCTAssertEqual(failureKind(createAnswer), "conflict")
        let replaceAnswer = try await respond(["operation": "vault.write", "path": "New/Made.md", "base64": Data([1, 2]).base64EncodedString(), "expectation": ["kind": "replace"]])
        XCTAssertNil(replaceAnswer["failure"])
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("New/Made.md")), Data([1, 2]))
    }

    func testPathsOutsideTheVaultAreRefused() async throws {
        let answer = try await respond(["operation": "vault.read", "path": "../outside.txt", "encoding": "text"])
        XCTAssertNotNil(failureKind(answer))
    }

    func testRemovingRenamingAndCopying() async throws {
        try write("a", to: "Folder/Note.md")
        let copyAnswer = try await respond(["operation": "vault.copy", "path": "Folder", "destinationPath": "Copy"])
        XCTAssertNil(copyAnswer["failure"])
        XCTAssertEqual(try read("Copy/Note.md"), "a")
        let renameAnswer = try await respond(["operation": "vault.rename", "path": "Copy/Note.md", "destinationPath": "Copy/Renamed.md"])
        XCTAssertNil(renameAnswer["failure"])
        let notEmptyAnswer = try await respond(["operation": "vault.remove", "path": "Folder", "method": "permanent", "isRecursive": false, "isFolderExpected": true])
        XCTAssertEqual(failureKind(notEmptyAnswer), "notEmpty")
        let trashAnswer = try await respond(["operation": "vault.remove", "path": "Copy/Renamed.md", "method": "vaultSetting"])
        XCTAssertEqual(trashAnswer["outcome"] as? String, "vaultTrash", "The vault's “Deleted files” setting decides.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent(".trash/Renamed.md").path))
        let missingAnswer = try await respond(["operation": "vault.remove", "path": "Gone.md", "method": "permanent"])
        XCTAssertEqual(failureKind(missingAnswer), "missing")
    }

    // MARK: Editor changes

    func testEditorChangeReplacesOnlyWhatDiffers() throws {
        let edit = try XCTUnwrap(CommunityPluginEditorChange.edit(from: "alpha beta gamma", to: "alpha **beta** gamma", selectionAnchor: 14, selectionHead: 14))
        XCTAssertEqual(edit.range, NSRange(location: 6, length: 4))
        XCTAssertEqual(edit.replacement, "**beta**")
        XCTAssertEqual(edit.selectionAfter, NSRange(location: 14, length: 0))
        XCTAssertNil(CommunityPluginEditorChange.edit(from: "same", to: "same", selectionAnchor: 0, selectionHead: 0))
    }

    func testEditorChangeNeverSplitsASurrogatePair() throws {
        // 😀 and 😁 share their first UTF-16 unit.
        let edit = try XCTUnwrap(CommunityPluginEditorChange.edit(from: "a😀b", to: "a😁b", selectionAnchor: 0, selectionHead: 0))
        XCTAssertEqual(edit.range, NSRange(location: 1, length: 2))
        XCTAssertEqual(edit.replacement, "😁")
    }

    func testAPluginsSelectionIsReadEitherWayAndKeptInsideTheText() {
        XCTAssertEqual(CommunityPluginEditorChange.selection(anchor: 9, head: 4, inTextOfLength: 20), NSRange(location: 4, length: 5))
        XCTAssertEqual(CommunityPluginEditorChange.selection(anchor: 18, head: 40, inTextOfLength: 20), NSRange(location: 18, length: 2))
        XCTAssertEqual(CommunityPluginEditorChange.selection(anchor: -3, head: -3, inTextOfLength: 20), NSRange(location: 0, length: 0))
    }

    // MARK: Installing

    func testNewestCompatibleReleaseIsChosenFromVersionsFile() {
        let versions = Data("{\"1.0.0\": \"0.15.0\", \"2.0.0\": \"1.4.0\", \"3.0.0\": \"9.0.0\", \"2.1.0\": \"1.5.0\"}".utf8)
        XCTAssertEqual(CommunityPluginInstaller.newestCompatibleVersion(versionsData: versions, providedApiVersion: "1.14.4"), "2.1.0")
        XCTAssertNil(CommunityPluginInstaller.newestCompatibleVersion(versionsData: versions, providedApiVersion: "0.1.0"))
    }

    /// A pre-release comes before its release, and a leading `v` is no part of the number:
    /// `1.2.0-beta.3` counted as newer than `1.2.0`, and `v2.0.0` as `0.0.0`.
    func testVersionsCompareAsSemanticVersions() {
        XCTAssertEqual(ObsidianVersionNumber.compare("1.2.0-beta.3", "1.2.0"), .orderedAscending)
        XCTAssertEqual(ObsidianVersionNumber.compare("1.2.0", "1.2.0-beta"), .orderedDescending)
        XCTAssertEqual(ObsidianVersionNumber.compare("1.2.0-beta.2", "1.2.0-beta.10"), .orderedAscending)
        XCTAssertEqual(ObsidianVersionNumber.compare("1.2.0-alpha", "1.2.0-beta"), .orderedAscending)
        XCTAssertEqual(ObsidianVersionNumber.compare("1.2.0-beta", "1.2.0-beta.1"), .orderedAscending)
        XCTAssertEqual(ObsidianVersionNumber.compare("v2.0.0", "1.9.0"), .orderedDescending)
        XCTAssertEqual(ObsidianVersionNumber.compare("1.3.0+build.5", "1.3.0"), .orderedSame)
    }

    /// The stable release wins over its beta, and the same file always picks the same one.
    func testTheNewestStableReleaseIsChosenOverItsBetaAndTiesAreSettled() {
        let versions = Data("{\"1.3.0-beta.1\": \"1.0.0\", \"1.3.0\": \"1.0.0\", \"1.2.0\": \"1.0.0\"}".utf8)
        XCTAssertEqual(CommunityPluginInstaller.newestCompatibleVersion(versionsData: versions, providedApiVersion: "1.14.4"), "1.3.0")
        let equalVersions = Data("{\"1.2\": \"1.0.0\", \"1.2.0\": \"1.0.0\"}".utf8)
        for _ in 1...20 {
            XCTAssertEqual(CommunityPluginInstaller.newestCompatibleVersion(versionsData: equalVersions, providedApiVersion: "1.14.4"), "1.2.0")
        }
    }

    func testRepositoriesMustBeOwnerAndName() {
        XCTAssertTrue(CommunityPluginInstaller.isUsableRepository("blacksmithgu/obsidian-dataview"))
        for repository in ["owner", "owner/", "/name", "owner/name/extra", "../name", "owner/..", "owner/na me"] {
            XCTAssertFalse(CommunityPluginInstaller.isUsableRepository(repository), repository)
        }
    }

    /// The field took `owner/name` only: with the page's address pasted, Install stayed off without a word.
    func testARepositoryIsFoundInItsAddressOnGitHub() {
        for text in ["owner/name", " owner/name\n", "https://github.com/owner/name", "http://www.GitHub.com/owner/name/", "github.com/owner/name.git",
                     "https://github.com/owner/name?tab=readme-ov-file#install"] {
            XCTAssertEqual(CommunityPluginInstaller.repository(typedAs: text), "owner/name", text)
        }
        for text in ["", "owner", "https://example.com/owner/name", "https://github.com/owner", "owner/name/issues"] {
            XCTAssertNil(CommunityPluginInstaller.repository(typedAs: text), text)
        }
    }

    /// One entry without an author kept the whole directory, thousands of plugins, from being listed.
    func testAnEntryThatCannotBeReadLeavesTheOthersOfTheDirectory() {
        let directory = Data(#"""
        [{"id": "first", "name": "First", "author": "a", "description": "One.", "repo": "a/first"},
         {"id": "no-author", "name": "No author", "description": "Two.", "repo": "a/second"},
         null, 7,
         {"id": "last", "name": "Last", "author": "b", "description": "Three.", "repo": "b/last"}]
        """#.utf8)
        XCTAssertEqual(CommunityPluginInstaller.usableEntries(in: directory)?.map(\.id), ["first", "last"])
        XCTAssertNil(CommunityPluginInstaller.usableEntries(in: Data("{\"message\": \"Not found\"}".utf8)), "Something else than a list is told.")
        XCTAssertNil(CommunityPluginInstaller.usableEntries(in: Data(#"[{"identifier": "first"}]"#.utf8)), "A list of another form is told, not shown as empty.")
    }

    func testDirectorySearchPutsThePluginWithThatNameFirst() {
        func entry(_ name: String, description: String = "", author: String = "someone") -> CommunityPluginDirectoryEntry {
            CommunityPluginDirectoryEntry(id: name.lowercased().replacingOccurrences(of: " ", with: "-"), name: name, author: author, description: description, repo: "owner/" + name)
        }
        let directory = [
            entry("Rewarder", description: "Reward yourself for completing tasks."), entry("Task Collector"), entry("Calendar"),
            entry("Big Tasks Board"), entry("Tasks", description: "Track tasks across your vault."), entry("Tasks Calendar Wrapper"),
            entry("Daily", author: "tasks-lover"),
        ]
        XCTAssertEqual(CommunityPluginDirectoryEntry.search(directory, for: " tasks ").map(\.name),
                       ["Tasks", "Tasks Calendar Wrapper", "Big Tasks Board", "Rewarder", "Daily"])
        XCTAssertEqual(CommunityPluginDirectoryEntry.search(directory, for: "").map(\.name), directory.map(\.name))
    }

    func testMarkdownIsRenderedForPluginViews() throws {
        let html = try CommunityPluginMarkdownRendering.html(for: "# Title\n\nSome *text*.")
        XCTAssertTrue(html.contains("<h1>Title</h1>"))
        XCTAssertTrue(html.contains("<em>text</em>"))
    }

    func testRenderedMarkdownHasObsidiansHighlightsAndCalloutsAndNoFrontmatter() throws {
        let markdown = """
        ---
        tags: [sweep]
        ---
        A ==highlight== and `==code==`.

        > [!tip] A callout
        > Callout body.
        >
        > > [!note]-
        > > Inner.

        > A plain quote

        ```
        ==kept==
        ```
        """
        let html = try CommunityPluginMarkdownRendering.html(for: markdown)
        XCTAssertFalse(html.contains("sweep"), "the frontmatter is hidden, as Obsidian hides it")
        XCTAssertTrue(html.contains("A <mark>highlight</mark> and <code>==code==</code>"), html)
        XCTAssertTrue(html.contains("<div data-callout-metadata=\"\" data-callout-fold=\"\" data-callout=\"tip\" class=\"callout\"><div class=\"callout-title\"><div class=\"callout-icon\"></div><div class=\"callout-title-inner\">A callout</div></div><div class=\"callout-content\"><p>Callout body.</p>"), html)
        XCTAssertTrue(html.contains("data-callout=\"note\" class=\"callout is-collapsible is-collapsed\""), html)
        XCTAssertTrue(html.contains("<div class=\"callout-title-inner\">Note</div>"), "an empty title is the type's name")
        XCTAssertTrue(html.contains("<blockquote>\n<p>A plain quote</p>\n</blockquote>"), html)
        XCTAssertTrue(html.contains("==kept=="))
        XCTAssertEqual(html.components(separatedBy: "<div").count - 1, 10, "two callouts of five elements each")
        XCTAssertEqual(html.components(separatedBy: "</div>").count - 1, 10, "and every one is closed")
    }
}
