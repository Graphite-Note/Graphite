/**
 * File: NoteSharingTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: Sharing a note of an open vault: the forms offered, the file made for each, the unsaved text it includes, the
 *              files named as missing, the temporary folder removed, and what the apps that take text get.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
 */

import XCTest
import PDFKit
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class NoteSharingTests: XCTestCase {
    private var vault: TemporaryVault!
    private var workspace: WorkspaceModel!
    private let trip = try! VaultPath("Travel/Trip.md")

    private func openVault(_ files: [String: String]) async throws {
        vault = try TemporaryVault.make(prefix: "NoteSharing", files: files, for: self)
        workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault.root)
        try await waitUntil("the vault is indexed") { workspace.indexScan.hasFinished }
    }

    private func sharing(_ note: VaultPath) async throws -> NoteSharing {
        let sharing = NoteSharing(source: try XCTUnwrap(workspace.noteShareSource(for: note)))
        await sharing.readNote()
        return sharing
    }

    private func unpackedPaths(of archive: URL) throws -> Set<String> {
        let folder = try TemporaryVault.make(prefix: "NoteSharingUnpacked", for: self).root
        let unpacked = try ZipArchiveUnpacking.unpack(archive, into: folder)
        XCTAssertEqual(unpacked.leftOutEntries.count, 0)
        return Set(try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { path in !(path as NSString).pathExtension.isEmpty })
    }

    func testTheAttachmentsAreOfferedOnlyForANoteThatEmbedsSomething() async throws {
        try await openVault(["Travel/Trip.md": "![[Day one]]", "Day one.md": "See [[Travel/Trip]]."])
        let tripForms = try await sharing(trip).forms, dayForms = try await sharing(VaultPath("Day one.md")).forms
        XCTAssertEqual(tripForms, [.markdownFile, .noteWithAttachments, .pdf])
        XCTAssertEqual(dayForms, [.markdownFile, .pdf])
    }

    func testTheZIPHoldsWhatTheNoteEmbedsAndIsRemovedOnceTheShareSheetCloses() async throws {
        try await openVault(["Travel/Trip.md": "![[Day one]] [[Budget]]", "Notes/Day one.md": "![[ticket.pdf]] ![[Trip]]",
                             "Attachments/ticket.pdf": "ticket", "Budget.md": "secret"])
        let sharing = try await sharing(trip)
        sharing.choose(.noteWithAttachments)
        try await waitUntil("the ZIP is ready") { sharing.parcel != nil }
        let parcel = try XCTUnwrap(sharing.parcel)
        XCTAssertEqual(parcel.location.lastPathComponent, "Trip.zip")
        XCTAssertEqual(try unpackedPaths(of: parcel.location), ["Trip/Travel/Trip.md", "Trip/Notes/Day one.md", "Trip/Attachments/ticket.pdf"])

        sharing.shareSheetClosed(sent: false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(parcel.temporaryFolder).path))
        XCTAssertFalse(sharing.isSent, "a share that was not sent leaves the choices open")
    }

    func testAMissingFileIsNamedBeforeTheZIPIsSent() async throws {
        try await openVault(["Travel/Trip.md": "![[gone.png]] ![[photo.png]]", "photo.png": "picture"])
        let sharing = try await sharing(trip)
        sharing.choose(.noteWithAttachments)
        try await waitUntil("the question about the missing file") { if case .confirming = sharing.phase { true } else { false } }
        guard case .confirming(_, let leftOut) = sharing.phase else { return XCTFail("The missing file is said.") }
        XCTAssertEqual(leftOut, "“gone.png” could not be found or downloaded, so it is not in the ZIP.")
        XCTAssertNil(sharing.parcel)
        sharing.shareWithoutLeftOutFiles()
        XCTAssertEqual(try unpackedPaths(of: XCTUnwrap(sharing.parcel).location), ["Trip/Travel/Trip.md", "Trip/photo.png"])
        sharing.shareSheetClosed(sent: false)
    }

    func testTheMarkdownFileHasTheLastEditsAndGoesAsTextToAnAppThatTakesText() async throws {
        try await openVault(["Travel/Trip.md": "Before"])
        await workspace.open(trip)
        try XCTUnwrap(workspace.markdownSession).text = "Typed a moment ago"
        let sharing = try await sharing(trip)
        sharing.choose(.markdownFile)
        try await waitUntil("the note is ready") { sharing.parcel != nil }
        let provider = try XCTUnwrap(sharing.parcel).itemProvider
        XCTAssertEqual(provider.registeredTypeIdentifiers.first, SharedNoteParcel.markdownType.identifier, "files come first")

        let text = await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: String.self) { text, _ in continuation.resume(returning: text) }
        }
        XCTAssertEqual(text, "Typed a moment ago")
        let file = await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(for: SharedNoteParcel.markdownType) { location, _, _ in
                continuation.resume(returning: location.map { location in (location.lastPathComponent, try? String(contentsOf: location, encoding: .utf8)) })
            }
        }
        XCTAssertEqual(file?.0, "Trip.md")
        XCTAssertEqual(file?.1, "Typed a moment ago")
    }

    /// A PDF full of ink beside the note took seconds to save before the choices came.
    func testTheFormsAreOfferedWhileOtherDocumentsAreSavedAndTheZIPWaitsForThem() async throws {
        try await openVault(["Travel/Trip.md": "![[Day one]]", "Day one.md": "Before"])
        let source = try XCTUnwrap(workspace.noteShareSource(for: trip)), dayLocation = vault.root.appendingPathComponent("Day one.md")
        let (otherSaves, finishOtherSaves) = AsyncStream.makeStream(of: Never.self)
        let sharing = NoteSharing(source: NoteShareSource(
            note: source.note, vaultRoot: source.vaultRoot, saveNote: source.saveNote,
            saveOtherDocuments: {
                for await _ in otherSaves {}
                try? Data("Last edit".utf8).write(to: dayLocation)
            },
            noteText: source.noteText, embeddedText: source.embeddedText, linkedFile: source.linkedFile, makePDF: source.makePDF))
        await sharing.readNote()
        XCTAssertEqual(sharing.forms, [.markdownFile, .noteWithAttachments, .pdf])

        sharing.choose(.markdownFile)
        try await waitUntil("the note's own file, which waits for nothing") { sharing.parcel != nil }
        sharing.shareSheetClosed(sent: false)

        sharing.choose(.noteWithAttachments)
        sharing.stopPreparing()
        try await waitUntil("the choices, at once after Cancel") { if case .choosing = sharing.phase { true } else { false } }
        XCTAssertNil(sharing.parcel)

        sharing.choose(.noteWithAttachments)
        finishOtherSaves.finish()
        try await waitUntil("the ZIP is ready") { sharing.parcel != nil }
        let unpacked = try TemporaryVault.make(prefix: "NoteSharingUnpacked", for: self).root
        _ = try ZipArchiveUnpacking.unpack(XCTUnwrap(sharing.parcel).location, into: unpacked)
        XCTAssertEqual(try String(contentsOf: unpacked.appendingPathComponent("Trip/Day one.md"), encoding: .utf8), "Last edit")
        sharing.shareSheetClosed(sent: false)
    }

    func testTheZIPHasWhatWasJustTypedInAnotherOpenNote() async throws {
        try await openVault(["Travel/Trip.md": "![[Day one]]", "Day one.md": "Before"])
        await workspace.open(try VaultPath("Day one.md"))
        try XCTUnwrap(workspace.markdownSession).text = "Typed a moment ago"
        let sharing = try await sharing(trip)
        sharing.choose(.noteWithAttachments)
        try await waitUntil("the ZIP is ready") { sharing.parcel != nil }
        let unpacked = try TemporaryVault.make(prefix: "NoteSharingUnpacked", for: self).root
        _ = try ZipArchiveUnpacking.unpack(XCTUnwrap(sharing.parcel).location, into: unpacked)
        XCTAssertEqual(try String(contentsOf: unpacked.appendingPathComponent("Trip/Day one.md"), encoding: .utf8), "Typed a moment ago")
        sharing.shareSheetClosed(sent: false)
    }

    func testThePDFIsMadeWithTheOptionsLastUsedInExportToPDF() async throws {
        try await openVault(["Travel/Trip.md": "# Trip\nText"])
        var options = workspace.preferences.notePDFExport.options
        options.orientation = .landscape
        workspace.preferences.notePDFExport.remember(options)
        let sharing = try await sharing(trip)
        sharing.choose(.pdf)
        try await waitUntil("the PDF is ready", timeoutSeconds: 60) { sharing.parcel != nil }
        let parcel = try XCTUnwrap(sharing.parcel)
        XCTAssertEqual(parcel.location.lastPathComponent, "Trip.pdf")
        let page = try XCTUnwrap(PDFDocument(url: parcel.location)?.page(at: 0)).bounds(for: .cropBox)
        XCTAssertGreaterThan(page.width, page.height)
        sharing.shareSheetClosed(sent: false)
    }

    func testALongListOfMissingFilesIsCounted() {
        XCTAssertNil(NoteShareWording.leftOut([]))
        XCTAssertEqual(NoteShareWording.leftOut(["a", "b", "c", "d", "e", "f", "g"]),
                       "“a”, “b”, “c”, “d”, “e”, and 2 more could not be found or downloaded, so they are not in the ZIP.")
    }

    func testTheFileMenuListsShareFirstWhereItIsGivenOne() throws {
        let path = try VaultPath("Note.md")
        let menu = NoteFileMenu(path: path, openingLink: "", vaultRoot: nil, showFileRecovery: nil, share: {}, move: {}, delete: {})
        XCTAssertEqual(menu.entries.first, .share)
        let macMenu = NoteFileMenu(path: path, openingLink: "", vaultRoot: nil, showFileRecovery: nil, move: {}, delete: {})
        XCTAssertFalse(macMenu.entries.contains(.share), "The Mac's menu has Share… on its first level")
    }
}
