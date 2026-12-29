/**
 * File: StickerIconSavingTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: A Genmoji or sticker chosen as a note's icon is saved as a PNG in the note's attachment folder, named
 *              "<note> icon.png", and written as `icon: "[[path]]"`, into a closed note's file and through an open
 *              note's session (Docs/Genmoji-icons-todo.md).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(macOS)
import XCTest
import ImageIO
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class StickerIconSavingTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!
    private var store: VaultStore!

    private let trip = "---\ntags: [travel]\n---\n# Trip to Lisbon\n"
    private let sticker = StickerPicture(imageContent: TestStickerContent.heic(sides: [40, 160]), contentDescription: "red disc")

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "StickerIconVault", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        store = VaultStore(root: vault)
        try trip.write(to: vault.appendingPathComponent("Trip to Lisbon.md"), atomically: true, encoding: .utf8)
    }

    private func makeWorkspace() async throws -> WorkspaceModel {
        _ = try await index.reconcile(root: vault)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = store
        workspace.index = index
        await workspace.listings.listAgain()
        return workspace
    }

    private func text(at relativePath: String) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func assertIsThePNGOfTheLargestSize(_ relativePath: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(vault.appendingPathComponent(relativePath) as CFURL, nil), file: file, line: line)
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.png", file: file, line: line)
        XCTAssertEqual(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil), file: file, line: line).width, 160, file: file, line: line)
    }

    func testAClosedNotesStickerIsSavedBesideItAndWrittenAsItsPictureIcon() async throws {
        let workspace = try await makeWorkspace()
        await workspace.saveStickerIcon(sticker, forNoteAt: try VaultPath("Trip to Lisbon.md"))
        XCTAssertNil(workspace.errorMessage)
        try assertIsThePNGOfTheLargestSize("Trip to Lisbon icon.png")
        XCTAssertEqual(try text(at: "Trip to Lisbon.md"), "---\ntags: [travel]\nicon: \"[[Trip to Lisbon icon.png]]\"\n---\n# Trip to Lisbon\n")
        XCTAssertEqual(NoteIconEditing.icon(in: try text(at: "Trip to Lisbon.md")), .picture(.vaultFile(linkTarget: "Trip to Lisbon icon.png")))
    }

    func testAStickerSavedInAFolderWithANumberSignIsTheNotesIcon() async throws {
        let note = try VaultPath("C# course/Lab.md")
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("C# course"), withIntermediateDirectories: true)
        try trip.write(to: vault.appendingPathComponent(note.rawValue), atomically: true, encoding: .utf8)
        // Attachments beside the note, so the picture's path holds the folder's `#`.
        try FileManager.default.createDirectory(at: vault.appendingPathComponent(".obsidian"), withIntermediateDirectories: true)
        try #"{"attachmentFolderPath": "./"}"#.write(to: vault.appendingPathComponent(".obsidian/app.json"), atomically: true, encoding: .utf8)
        let workspace = try await makeWorkspace()
        await workspace.saveStickerIcon(sticker, forNoteAt: note)
        XCTAssertNil(workspace.errorMessage)
        try assertIsThePNGOfTheLargestSize("C# course/Lab icon.png")
        let icon = try XCTUnwrap(NoteIconEditing.icon(in: try text(at: note.rawValue)))
        guard case .picture(let source) = icon else { return XCTFail("A picture icon, not \(icon)") }
        let picture = await workspace.notePicture(source, from: note)
        XCTAssertNotNil(picture, "The note finds its icon.")
        _ = try await index.reconcile(root: vault)
        let icons = try await index.noteIcons()
        XCTAssertEqual(icons[note], .picture(.vaultFile(linkTarget: "C# course/Lab icon.png")))
    }

    func testASecondStickerTakesAFreeNameAndReplacesTheIcon() async throws {
        let workspace = try await makeWorkspace()
        let note = try VaultPath("Trip to Lisbon.md")
        await workspace.saveStickerIcon(sticker, forNoteAt: note)
        await workspace.saveStickerIcon(sticker, forNoteAt: note)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Trip to Lisbon icon.png").path))
        let icon = try XCTUnwrap(NoteIconEditing.icon(in: try text(at: "Trip to Lisbon.md")))
        guard case .picture(.vaultFile(let linkTarget)) = icon else { return XCTFail("A picture icon, not \(icon)") }
        XCTAssertNotEqual(linkTarget, "Trip to Lisbon icon.png", "The first picture is not written over")
        try assertIsThePNGOfTheLargestSize(linkTarget)
    }

    func testAnOpenNotesStickerIsWrittenThroughItsSession() async throws {
        let workspace = try await makeWorkspace()
        let note = try VaultPath("Trip to Lisbon.md")
        _ = await workspace.open(note)
        let session = try XCTUnwrap(workspace.openMarkdownSession(at: note))
        await workspace.saveStickerIcon(sticker, forNoteAt: note)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(NoteIconEditing.icon(in: session.text), .picture(.vaultFile(linkTarget: "Trip to Lisbon icon.png")))
    }

    func testContentWithoutAPictureSavesNothingAndSaysWhy() async throws {
        let workspace = try await makeWorkspace()
        await workspace.saveStickerIcon(StickerPicture(imageContent: Data("no picture".utf8), contentDescription: ""),
                                        forNoteAt: try VaultPath("Trip to Lisbon.md"))
        XCTAssertEqual(workspace.errorMessage, StickerPicture.Failure.noPicture.errorDescription)
        XCTAssertEqual(try text(at: "Trip to Lisbon.md"), trip)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Trip to Lisbon icon.png").path))
    }
}
#endif
