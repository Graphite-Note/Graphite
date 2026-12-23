/**
 * File: WorkspaceDeepLinkVaultNamesTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: graphite:// links to vaults that share a folder name, obsidian://new with a full path, and links whose vault switch was skipped.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 02/11/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class WorkspaceDeepLinkVaultNamesTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var parentFolder: URL!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        parentFolder = try TemporaryVault.make(prefix: "DeepLinkNames", for: self).root.resolvingSymlinksInPath()
    }

    /// A vault folder named `name` inside a folder of its own, so two can share the name.
    private func makeVault(named name: String, in group: String, files: [String: String]) throws -> URL {
        let vault = parentFolder.appendingPathComponent(group).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        for (path, contents) in files { try Data(contents.utf8).write(to: vault.appendingPathComponent(path)) }
        return vault
    }

    /// HUNT-191: the link named the vault by its folder, and the first vault of that name opened.
    func testALinkCopiedInOneOfTwoSameNamedVaultsOpensThatVault() async throws {
        let firstVault = try makeVault(named: "Notes", in: "One", files: ["Note.md": "First."])
        let secondVault = try makeVault(named: "Notes", in: "Two", files: ["Note.md": "Second."])
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(firstVault)
        let firstIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        try await workspace.openFolderAsVault(secondVault)
        let secondIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let linkInSecond = workspace.openingLink(to: try VaultPath("Note.md"))
        try await workspace.openFolderAsVault(firstVault)
        let linkInFirst = workspace.openingLink(to: try VaultPath("Note.md"))

        XCTAssertTrue(linkInSecond.contains("vault=" + secondIdentifier.uuidString), "The vault is named by its identifier: \(linkInSecond)")
        XCTAssertTrue(linkInFirst.contains("vault=" + firstIdentifier.uuidString))

        await workspace.handle(try XCTUnwrap(URL(string: linkInSecond)))
        XCTAssertEqual(workspace.currentVaultIdentifier, secondIdentifier)
        XCTAssertEqual(workspace.selection?.rawValue, "Note.md")
        await workspace.handle(try XCTUnwrap(URL(string: linkInFirst)))
        XCTAssertEqual(workspace.currentVaultIdentifier, firstIdentifier)
    }

    /// Left open over the next vault, File Recovery restored the first vault's text over the next vault's note of that path.
    func testSheetsAboutANoteCloseWhenALinkOpensAnotherVault() async throws {
        let firstVault = try makeVault(named: "Biology", in: "One", files: ["Note.md": "First."])
        let secondVault = try makeVault(named: "Physics", in: "Two", files: ["Note.md": "Second."])
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(secondVault)
        let link = workspace.openingLink(to: try VaultPath("Note.md"))
        try await workspace.openFolderAsVault(firstVault)
        workspace.fileRecoveryRequest = FileRecoveryRequest(path: try VaultPath("Note.md"))
        workspace.noteShareRequest = NoteShareRequest(note: try VaultPath("Note.md"))

        await workspace.handle(try XCTUnwrap(URL(string: link)))

        XCTAssertEqual(workspace.selection?.rawValue, "Note.md")
        XCTAssertNil(workspace.fileRecoveryRequest)
        XCTAssertNil(workspace.noteShareRequest)
    }

    /// Left open over the next vault, Save as Template kept the first vault's note among the next vault's templates.
    func testSaveAsTemplateClosesWhenAnotherVaultOpens() async throws {
        let firstVault = try makeVault(named: "Biology", in: "One", files: ["Lab report.md": "# Aim\n"])
        let secondVault = try makeVault(named: "Physics", in: "Two", files: ["Note.md": "Second."])
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(firstVault)
        await workspace.open(try VaultPath("Lab report.md"))
        workspace.startSavingNoteAsTemplate()
        XCTAssertEqual(workspace.noteTemplateSaveRequest?.suggestedName, "Lab report")

        try await workspace.openFolderAsVault(secondVault)

        XCTAssertNil(workspace.noteTemplateSaveRequest)
    }

    /// A message being written in the system's share sheet went when a link opened another vault: Share closed under it.
    func testShareStaysUnderTheSystemsShareSheetWhenAnotherVaultOpensAndClosesWithIt() async throws {
        let firstVault = try makeVault(named: "Biology", in: "One", files: ["Note.md": "First."])
        let secondVault = try makeVault(named: "Physics", in: "Two", files: ["Note.md": "Second."])
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(firstVault)
        workspace.shareNote(at: try VaultPath("Note.md"))
        workspace.noteShareRequest = workspace.noteShareRequest?.whenSystemShareSheet(isShown: true)
        let shownRequest = workspace.noteShareRequest?.id

        try await workspace.openFolderAsVault(secondVault)

        XCTAssertNotNil(shownRequest)
        XCTAssertEqual(workspace.noteShareRequest?.id, shownRequest)
        XCTAssertNil(workspace.noteShareRequest?.whenSystemShareSheet(isShown: false), "The choices would share the next vault's note.")
    }

    /// The sheet still takes a tap while it closes for the next vault.
    func testAVersionOfTheVaultLeftIsNotRestoredIntoTheNext() async throws {
        let firstVault = try makeVault(named: "Biology", in: "One", files: ["Note.md": "First."])
        let secondVault = try makeVault(named: "Physics", in: "Two", files: ["Note.md": "Second."])
        let workspace = device.makeWorkspace()
        let path = try VaultPath("Note.md")
        try await workspace.openFolderAsVault(firstVault)
        let fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        try fileRecovery.takeSnapshot(of: "Earlier.", for: path, minimumInterval: 0)
        let snapshot = try XCTUnwrap(try fileRecovery.snapshots(for: path).first)
        try await workspace.openFolderAsVault(secondVault)

        await workspace.restore(snapshot, of: path)

        XCTAssertEqual(workspace.errorMessage, FileRecoveryRestoreError.versionOfAnotherVault(noteName: "Note.md").errorDescription)
        XCTAssertEqual(try String(contentsOf: secondVault.appendingPathComponent("Note.md"), encoding: .utf8), "Second.")
    }

    func testTheOpenVaultAnswersToItsNameBeforeAnotherVaultOfTheSameName() async throws {
        let firstVault = try makeVault(named: "Notes", in: "One", files: ["Note.md": "First."])
        let secondVault = try makeVault(named: "Notes", in: "Two", files: ["Note.md": "Second."])
        let workspace = device.makeWorkspace()
        for vault in [firstVault, secondVault, firstVault, secondVault] {
            try await workspace.openFolderAsVault(vault)
            XCTAssertTrue(workspace.isCurrentVault(named: "Notes"), "A link by name does not switch away from the open vault.")
        }
    }

    func testALinkNamesTheVaultByItsFolderWhenNoOtherVaultHasThatName() async throws {
        let vault = try makeVault(named: "Physics", in: "One", files: ["Note.md": "Note."])
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)

        XCTAssertEqual(workspace.openingLink(to: try VaultPath("Note.md")), "graphite://open?vault=Physics&file=Note",
                       "As Obsidian writes them, so the link works there too.")
    }

    /// HUNT-904: Copy Graphite URL of a note in `C#`, and the address of its section on a PDF, opened the note `C`.
    func testALinkToANoteInAFolderWithANumberSignOpensThatNote() async throws {
        let vault = try makeVault(named: "Study", in: "One", files: ["C.md": "The letter.", "Topic.md": "Another topic.", "Open.md": "Open."])
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("C#"), withIntermediateDirectories: true)
        try Data("# Pointers\n\nText.\n".utf8).write(to: vault.appendingPathComponent("C#/Topic.md"))
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let note = try VaultPath("C#/Topic.md")
        let section = SectionLink(notePath: note, subpath: "Pointers")
        let copiedURL = workspace.openingLink(to: note)
        for address in [copiedURL, copiedURL + "%23Pointers", try XCTUnwrap(workspace.sectionLinkAddress(for: section))] {
            await workspace.open(try VaultPath("Open.md"))
            await workspace.handle(try XCTUnwrap(URL(string: address)))
            XCTAssertEqual(workspace.selection, note, address)
            XCTAssertNil(workspace.errorMessage)
        }
        let sectionNote = await workspace.notePath(of: section)
        XCTAssertEqual(sectionNote, note, "The picture on the page is drawn from the same note.")

        await workspace.handle(try XCTUnwrap(URL(string: "graphite://open?vault=Study&file=C%23Heading")))
        XCTAssertEqual(workspace.selection?.rawValue, "C.md", "A heading's # still ends the path.")
    }

    /// HUNT-199: `path` was ignored for `new`, which made "Untitled" in the new-note folder.
    func testANewNoteLinkWithAFullPathMakesTheNoteAtThatPath() async throws {
        let vault = try makeVault(named: "Physics", in: "One", files: ["Open.md": "Open."])
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let notePath = vault.appendingPathComponent("Notes/Idea").path
        var components = URLComponents()
        components.scheme = "graphite"
        components.host = "new"
        components.queryItems = [URLQueryItem(name: "vault", value: "Physics"), URLQueryItem(name: "path", value: notePath), URLQueryItem(name: "content", value: "hello")]

        await workspace.handle(try XCTUnwrap(components.url))

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Notes/Idea.md"), encoding: .utf8), "hello")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Untitled.md").path))
        XCTAssertEqual(workspace.selection?.rawValue, "Notes/Idea.md")
    }

    func testANewNoteLinkWithAPathOutsideEveryVaultSaysSoAndMakesNothing() async throws {
        let vault = try makeVault(named: "Physics", in: "One", files: ["Open.md": "Open."])
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        var components = URLComponents()
        components.scheme = "graphite"
        components.host = "new"
        components.queryItems = [URLQueryItem(name: "path", value: "/nowhere/Else/Idea"), URLQueryItem(name: "content", value: "hello")]

        await workspace.handle(try XCTUnwrap(components.url))

        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Untitled.md").path))
    }

    // MARK: A vault open in another window

    /// Two windows of one process, each on a vault of its own with a `Note.md`; `broughtForward` counts how often the second came to the front.
    private func makeTwoWindows() async throws -> (first: WorkspaceModel, second: WorkspaceModel, secondVault: URL, broughtForward: () -> Int) {
        let processServices = device.makeServices()
        let first = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        let second = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        let secondVault = try makeVault(named: "Second", in: "Two", files: ["Note.md": "Second's own.", "Other.md": "Another."])
        try await first.openFolderAsVault(try makeVault(named: "First", in: "One", files: ["Note.md": "First's own."]))
        try await second.openFolderAsVault(secondVault)
        var count = 0
        second.openWindow.bringToFront = { count += 1 }
        return (first, second, secondVault, { count })
    }

    /// HUNT-538: the link replaced the vault of the window it arrived in.
    func testALinkToAVaultOpenInAnotherWindowGoesToThatWindow() async throws {
        let (first, second, secondVault, broughtForward) = try await makeTwoWindows()
        let firstIdentifier = first.currentVaultIdentifier

        await first.handle(try XCTUnwrap(URL(string: "graphite://open?vault=Second&file=Other")))

        XCTAssertEqual(first.currentVaultIdentifier, firstIdentifier, "The window keeps its vault.")
        XCTAssertEqual(second.selection?.rawValue, "Other.md")
        XCTAssertEqual(broughtForward(), 1)

        var linkWithPath = URLComponents()
        linkWithPath.scheme = "graphite"
        linkWithPath.host = "open"
        linkWithPath.queryItems = [URLQueryItem(name: "path", value: secondVault.appendingPathComponent("Note.md").path)]
        await first.handle(try XCTUnwrap(linkWithPath.url))

        XCTAssertEqual(first.currentVaultIdentifier, firstIdentifier)
        XCTAssertEqual(second.selection?.rawValue, "Note.md")
        XCTAssertEqual(broughtForward(), 2)
    }

    /// HUNT-538: the file was copied into the vault of the window it arrived in.
    func testAFileOpenedFromTheFinderIsShownInTheWindowWithItsVault() async throws {
        let (first, second, secondVault, broughtForward) = try await makeTwoWindows()

        await first.handle(secondVault.appendingPathComponent("Other.md"))

        XCTAssertEqual(second.selection?.rawValue, "Other.md")
        XCTAssertEqual(broughtForward(), 1)
        let firstRoot = try XCTUnwrap(first.folderAccess?.root)
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstRoot.appendingPathComponent("Other.md").path), "Nothing is copied.")
    }

    func testALinkIsFollowedWhereItArrivedWhenItsVaultIsOpenThereToo() async throws {
        let (first, second, secondVault, broughtForward) = try await makeTwoWindows()
        try await first.openFolderAsVault(secondVault)
        let shownInSecond = second.selection

        await first.handle(try XCTUnwrap(URL(string: "graphite://open?vault=Second&file=Other")))

        XCTAssertEqual(first.selection?.rawValue, "Other.md")
        XCTAssertEqual(second.selection, shownInSecond)
        XCTAssertEqual(broughtForward(), 0)
    }

    // MARK: A link whose vault switch was skipped

    /// Three vaults known to Graphite, `Third` open, each with its own `Note.md`.
    private func makeThreeVaults() throws -> (workspace: WorkspaceModel, first: URL, second: URL, third: URL) {
        (device.makeWorkspace(),
         try makeVault(named: "First", in: "One", files: ["Note.md": "First's own."]),
         try makeVault(named: "Second", in: "Two", files: ["Note.md": "Second's own."]),
         try makeVault(named: "Third", in: "Three", files: ["Note.md": "Third's own."]))
    }

    /// A link that waits for a switch running while a newer pick arrives: its own switch is skipped.
    private func handleLinkWhoseSwitchIsSkipped(_ link: URL, workspace: WorkspaceModel, first: URL, second: URL, third: URL) async throws {
        for vault in [first, second, third] { try await workspace.openFolderAsVault(vault) }
        let firstKnown = try XCTUnwrap(workspace.vaultLibrary.vaults.first { vault in vault.name == "First" })
        // Started in this order, each runs up to its first wait before the next starts.
        let runningSwitch = Task { try await workspace.openVault(firstKnown) }
        let linkFollowing = Task { await workspace.handle(link) }
        let newerPick = Task { try await workspace.openVault(firstKnown) }
        await linkFollowing.value
        try await runningSwitch.value
        try await newerPick.value
        XCTAssertEqual(workspace.currentVaultIdentifier, firstKnown.id)
    }

    private func assertEveryNoteIsAsItWas(first: URL, second: URL, third: URL, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(try String(contentsOf: first.appendingPathComponent("Note.md"), encoding: .utf8), "First's own.", file: file, line: line)
        XCTAssertEqual(try String(contentsOf: second.appendingPathComponent("Note.md"), encoding: .utf8), "Second's own.", file: file, line: line)
        XCTAssertEqual(try String(contentsOf: third.appendingPathComponent("Note.md"), encoding: .utf8), "Third's own.", file: file, line: line)
    }

    /// The link named `Second`; it must not overwrite the same-named note of whichever vault is open.
    func testALinkWhoseSwitchWasSkippedDoesNotOverwriteANoteOfTheVaultOpen() async throws {
        let (workspace, first, second, third) = try makeThreeVaults()
        var components = URLComponents()
        components.scheme = "graphite"
        components.host = "new"
        components.queryItems = [URLQueryItem(name: "vault", value: "Second"), URLQueryItem(name: "file", value: "Note"),
                                 URLQueryItem(name: "content", value: "From the link"), URLQueryItem(name: "overwrite", value: "true")]
        try await handleLinkWhoseSwitchIsSkipped(try XCTUnwrap(components.url), workspace: workspace, first: first, second: second, third: third)
        try assertEveryNoteIsAsItWas(first: first, second: second, third: third)
        XCTAssertNotNil(workspace.errorMessage, "The person is told the link was not followed: its content would otherwise be lost silently.")
    }

    func testALinkByFullPathWhoseSwitchWasSkippedDoesNotActInTheVaultOpen() async throws {
        let (workspace, first, second, third) = try makeThreeVaults()
        var components = URLComponents()
        components.scheme = "graphite"
        components.host = "new"
        components.queryItems = [URLQueryItem(name: "path", value: second.appendingPathComponent("Note").path),
                                 URLQueryItem(name: "content", value: "From the link"), URLQueryItem(name: "overwrite", value: "true")]
        try await handleLinkWhoseSwitchIsSkipped(try XCTUnwrap(components.url), workspace: workspace, first: first, second: second, third: third)
        try assertEveryNoteIsAsItWas(first: first, second: second, third: third)
        XCTAssertNotNil(workspace.errorMessage)
    }
}
