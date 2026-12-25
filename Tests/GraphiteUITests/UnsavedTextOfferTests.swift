/**
 * File: UnsavedTextOfferTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Text a failed save left in a draft is told once as its vault opens, with a way to open the note, and only when
 *              no window brings it back by itself.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class UnsavedTextOfferTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var processServices: ProcessServices!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        processServices = device.makeServices()
    }

    /// The person was told to open the note, and had to find it: nothing in the message led there.
    func testTheOfferOpensTheNoteWithItsTextAndSaysNothingMore() async throws {
        let (vault, vaultIdentifier) = try await vaultWithDrafts(["Lecture.md": "typed"], files: ["Lecture.md": "saved"])
        let window = await openWindow(on: vaultIdentifier)
        let offer = try XCTUnwrap(window.unsavedTextOffer)
        XCTAssertEqual(offer.paths, [try VaultPath("Lecture.md")])

        await window.openFiles(of: offer)

        let note = try XCTUnwrap(window.openMarkdownSession(at: try VaultPath("Lecture.md")))
        XCTAssertEqual(note.text, "typed")
        XCTAssertNil(window.errorMessage, "The offer has said it.")
        try await note.save()
        XCTAssertEqual(try text(of: "Lecture.md", in: vault), "typed")
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts, [])
    }

    /// Only the opened note can show that its file changed since.
    func testAConflictIsStillToldInTheOpenedNote() async throws {
        let (vault, vaultIdentifier) = try await vaultWithDrafts(["Lecture.md": "typed"], files: ["Lecture.md": "saved"])
        try Data("from another device".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        let window = await openWindow(on: vaultIdentifier)

        await window.openFiles(of: try XCTUnwrap(window.unsavedTextOffer))

        XCTAssertTrue(window.errorMessage?.contains("the file has changed since") == true, window.errorMessage ?? "no message")
        XCTAssertEqual(try text(of: "Lecture.md", in: vault), "from another device")
    }

    func testAllFilesOpenInTabsOfTheirOwn() async throws {
        let files = ["First.md": "one", "Second.md": "two", "Third.md": "three"]
        let (_, vaultIdentifier) = try await vaultWithDrafts(["First.md": "one more", "Third.md": "three more"], files: files)
        let window = await openWindow(on: vaultIdentifier)

        await window.openFiles(of: try XCTUnwrap(window.unsavedTextOffer))

        XCTAssertEqual(Set(window.layout.allTabs.compactMap(\.path?.rawValue)), ["First.md", "Third.md"])
        XCTAssertEqual(window.layout.activeTab.path?.rawValue, "First.md")
        XCTAssertNil(window.errorMessage)
    }

    /// Opened from a link, as the vault opens: its text is back in it, which the note says itself.
    func testANoteThatOpensByItselfIsLeftOutOfTheOffer() async throws {
        let (_, vaultIdentifier) = try await vaultWithDrafts(["Behind.md": "typed behind", "Front.md": "typed in front"],
                                                             files: ["Behind.md": "saved", "Front.md": "saved"])
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await window.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: try VaultPath("Front.md"))

        XCTAssertEqual(window.unsavedTextOffer?.paths, [try VaultPath("Behind.md")])
        XCTAssertEqual(window.openMarkdownSession(at: try VaultPath("Front.md"))?.text, "typed in front")
    }

    /// A tab behind another loads its note when it is chosen, which can be never.
    func testADraftOfANoteInATabBehindIsOfferedAndOneInFrontIsNot() async throws {
        let (vault, vaultIdentifier) = try await vaultWithDrafts([:], files: ["Behind.md": "saved", "Front.md": "saved"])
        let first = await openWindow(on: vaultIdentifier)
        await first.open(try VaultPath("Behind.md"))
        await first.open(try VaultPath("Front.md"), placement: .newTab)
        let tabs = try XCTUnwrap(WindowTabs.layout(in: first.windowTabsToKeep(), forVault: vaultIdentifier))
        processServices = device.makeServices()
        for (path, contents) in ["Behind.md": "typed behind", "Front.md": "typed in front"] {
            try await keepDraft(contents, of: path, in: vault, vaultIdentifier: vaultIdentifier)
        }

        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await window.openVaultOfWindow(vaultIdentifier, tabs: .window(tabs), showing: nil)
        await window.loadDocumentIfNeeded(for: window.layout.activeTab.id) // As its pane does once it is drawn.

        XCTAssertEqual(window.markdownSession?.text, "typed in front")
        XCTAssertEqual(window.unsavedTextOffer?.paths, [try VaultPath("Behind.md")])
    }

    func testTextThatIsInItsFileAfterAllIsLetGoOfWithoutAWord() async throws {
        let (vault, vaultIdentifier) = try await vaultWithDrafts(["Lecture.md": "typed"], files: ["Lecture.md": "saved"])
        try Data("typed".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        let window = await openWindow(on: vaultIdentifier)

        XCTAssertNil(window.unsavedTextOffer)
        XCTAssertNil(window.errorMessage)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts, [])
    }

    func testASecondWindowOnTheVaultSaysNothingAgain() async throws {
        let (_, vaultIdentifier) = try await vaultWithDrafts(["Lecture.md": "typed"], files: ["Lecture.md": "saved"])
        let first = await openWindow(on: vaultIdentifier)
        let second = await openWindow(on: vaultIdentifier)
        XCTAssertNotNil(first.unsavedTextOffer)
        XCTAssertNil(second.unsavedTextOffer)
    }

    /// Told for the whole run of the app at the first opening, a text kept later was found only at the next launch.
    func testTextKeptLaterInTheRunIsToldWhenTheVaultOpensAgain() async throws {
        let (vault, vaultIdentifier) = try await vaultWithDrafts(["First.md": "typed"], files: ["First.md": "saved", "Second.md": "saved"])
        let window = await openWindow(on: vaultIdentifier)
        XCTAssertEqual(window.unsavedTextOffer?.paths, [try VaultPath("First.md")])
        try await keepDraft("typed later", of: "Second.md", in: vault, vaultIdentifier: vaultIdentifier)
        let later = await openWindow(on: vaultIdentifier)
        XCTAssertEqual(later.unsavedTextOffer?.paths, [try VaultPath("Second.md")])
    }

    // MARK: Helpers

    private func openWindow(on vaultIdentifier: UUID) async -> WorkspaceModel {
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await window.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: nil)
        return window
    }

    /// A vault Graphite knows, with drafts an app that ended left for `drafts`' notes. The services are a new process's.
    private func vaultWithDrafts(_ drafts: [String: String], files: [String: String]) async throws -> (vault: URL, identifier: UUID) {
        let vault = try TemporaryVault.make(prefix: "OfferVault", files: files, for: self).root.resolvingSymlinksInPath()
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        processServices = device.makeServices()
        for (path, contents) in drafts { try await keepDraft(contents, of: path, in: vault, vaultIdentifier: vaultIdentifier) }
        return (vault, vaultIdentifier)
    }

    private func keepDraft(_ contents: String, of rawPath: String, in vault: URL, vaultIdentifier: UUID) async throws {
        let path = try VaultPath(rawPath)
        let revision = try await VaultStore(root: vault).read(path).revision
        let draft = UnsavedDocumentDraft(path: path, contents: Data(contents.utf8), baseRevision: revision, date: Date())
        let isKept = await processServices.unsavedDrafts.keep(draft, inVault: vaultIdentifier)
        XCTAssertTrue(isKept)
    }

    private func text(of relativePath: String, in vault: URL) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
