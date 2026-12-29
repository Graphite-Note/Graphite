/**
 * File: NoteDroppedPicturesHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Several photos dropped or pasted into a note on the iPhone become pictures in the vault's attachment
 *              folder, embedded one after another in their order, never the address of their files, and files of
 *              the file list are linked, in the hosted workspace.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import UniformTypeIdentifiers
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// The drag from Messages that put `file:///private/var/mobile/…` into a note. The drag itself
/// is the system's and is not synthesized: the test hands the editor the item providers a drop
/// delivers, through the paste delegate's `transform` as UIKit's text drop does and through
/// `paste(itemProviders:)`, and pastes several pictures through the general pasteboard.
@MainActor
final class NoteDroppedPicturesHostedTests: XCTestCase {
    private var window: UIWindow?
    private var vaultRoot: URL!

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testPhotosOfferedByTheirFileAddressesLandAsPicturesInTheirOrder() async throws {
        let (session, editor) = try await openEditor(noteText: "Trip\n")
        let sources = try temporaryFolder()
        let heicPhoto = sources.appendingPathComponent("IMG_0001.HEIC")
        try XCTUnwrap(picture(color: .systemRed).heicData()).write(to: heicPhoto)
        let pngPhoto = sources.appendingPathComponent("IMG_0002.PNG")
        try XCTUnwrap(picture(color: .systemBlue).pngData()).write(to: pngPhoto)
        let jpegData = try XCTUnwrap(picture(color: .systemGreen).jpegData(compressionQuality: 0.8))

        // As Messages offers them: the file's address only. Then a photo offered by its type.
        let photoByType = NSItemProvider()
        photoByType.registerDataRepresentation(forTypeIdentifier: UTType.jpeg.identifier, visibility: .all) { completion in
            completion(jpegData, nil)
            return nil
        }
        photoByType.suggestedName = "IMG_0003"
        editor.selectedRange = NSRange(location: (session.text as NSString).length, length: 0)
        editor.paste(itemProviders: [fileAddressProvider(heicPhoto), fileAddressProvider(pngPhoto), photoByType])

        try await waitUntil("three embeds in the note") { session.text.components(separatedBy: "![[").count == 4 }
        XCTAssertFalse(session.text.contains("file:"), "No file address is inserted: \(session.text)")
        XCTAssertFalse(session.text.contains("/private/"), session.text)
        let embedded = embeddedNames(in: session.text)
        XCTAssertEqual(embedded, ["IMG_0001.jpg", "IMG_0002.png", "IMG_0003.jpg"], "Each lands in the order dropped; the HEIC photo as a JPEG.")
        for name in embedded {
            XCTAssertNotNil(UIImage(contentsOfFile: vaultRoot.appendingPathComponent(name).path), "\(name) is a picture in the vault.")
        }
    }

    /// As a JPEG, the clear part of a cut-out was black in the note.
    func testACutOutKeepsItsClearPart() async throws {
        let (session, editor) = try await openEditor(noteText: "Trip\n")
        let sources = try temporaryFolder()
        let cutOut = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
            UIColor.systemRed.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 30))
        }
        let heicData = try XCTUnwrap(cutOut.heicData())
        let file = sources.appendingPathComponent("Cut-out 1.HEIC")
        try heicData.write(to: file)
        let byType = NSItemProvider()
        byType.registerDataRepresentation(forTypeIdentifier: UTType.heic.identifier, visibility: .all) { completion in
            completion(heicData, nil)
            return nil
        }
        byType.suggestedName = "Cut-out 2"
        editor.selectedRange = NSRange(location: (session.text as NSString).length, length: 0)
        editor.paste(itemProviders: [fileAddressProvider(file), byType])

        try await waitUntil("two embeds in the note") { session.text.components(separatedBy: "![[").count == 3 }
        XCTAssertEqual(embeddedNames(in: session.text), ["Cut-out 1.png", "Cut-out 2.png"])
    }

    /// A real drop on the note's text goes through UIKit's text drop, which hands each item to the paste delegate's
    /// `transform` one after another (seen with three photos dragged from Photos on an iPad simulator, 2026-12-19:
    /// nothing landed, as each picture was left to UIKit's default, which no Markdown holds). They land where the drop
    /// delegate saw them let go (`incomingDropLocation`), not at the cursor: the same drag, once the pictures landed, put
    /// them above the note's title, where the cursor of a note never tapped is.
    func testPhotosDroppedThroughUIKitsTextDropLandAsPicturesInTheirOrderWhereLetGo() async throws {
        let (session, editor) = try await openEditor(noteText: "Trip\nEnd\n")
        let photos = try [(UIColor.systemRed, "IMG_0004"), (.systemGreen, "IMG_0005"), (.systemBlue, "IMG_0006")].map { color, name in
            let data = try XCTUnwrap(picture(color: color).jpegData(compressionQuality: 0.8))
            let provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: UTType.jpeg.identifier, visibility: .all) { completion in
                completion(data, nil)
                return nil
            }
            provider.suggestedName = name
            return (provider: provider, data: data)
        }
        editor.selectedRange = NSRange(location: 0, length: 0)
        editor.incomingDropLocation = ("Trip\n" as NSString).length
        let pasteDelegate = try XCTUnwrap(editor.pasteDelegate)
        let items = photos.map { photo in DroppedTextItem(photo.provider) }
        for item in items { pasteDelegate.textPasteConfigurationSupporting?(editor, transform: item) }

        XCTAssertEqual(items.map(\.result), Array(repeating: .noResult, count: 3), "UIKit inserts nothing of its own for a picture.")
        try await waitUntil("three embeds in the note") { session.text.components(separatedBy: "![[").count == 4 }
        let embedded = embeddedNames(in: session.text)
        XCTAssertEqual(embedded, ["IMG_0004.jpg", "IMG_0005.jpg", "IMG_0006.jpg"], "In the order dragged.")
        XCTAssertEqual(embedded.compactMap { name in try? Data(contentsOf: vaultRoot.appendingPathComponent(name)) }, photos.map(\.data))
        let text = session.text
        XCTAssertTrue(text.hasPrefix("Trip\n"), "Not at the cursor, at the start: \(text)")
        let lastEmbed = try XCTUnwrap(text.range(of: "![[", options: .backwards))
        XCTAssertLessThan(lastEmbed.lowerBound, try XCTUnwrap(text.range(of: "End")).lowerBound, "Between the lines the drop was let go: \(text)")
    }

    /// Seen in the iPad simulator on 2026-12-29: a picture dragged from the file list into the text was taken, with the green
    /// plus beside it, and nothing was inserted, as UIKit was left to insert an item it cannot read.
    func testFilesOfTheFileListAreLinkedWhereLetGo() async throws {
        let (session, editor) = try await openEditor(noteText: "Trip\nEnd\n", otherFiles: ["Hills.jpg": "picture", "Packing.md": "Boots"])
        editor.selectedRange = NSRange(location: 0, length: 0)
        editor.incomingDropLocation = ("Trip" as NSString).length
        let pasteDelegate = try XCTUnwrap(editor.pasteDelegate)
        let items = ["Hills.jpg", "Packing.md"].map { name in
            let dragged = VaultItemTransfer(path: name, fileLocation: vaultRoot.appendingPathComponent(name), vaultRoot: vaultRoot)
            let provider = NSItemProvider()
            provider.register(dragged)
            return DroppedTextItem(provider)
        }
        for item in items { pasteDelegate.textPasteConfigurationSupporting?(editor, transform: item) }

        XCTAssertEqual(items.map(\.result), [.noResult, .noResult])
        try await waitUntil("both links") { session.text.contains("Hills.jpg") && session.text.contains("[[Packing]]") }
        XCTAssertTrue(session.text.hasPrefix("Trip") && session.text.hasSuffix("End\n"), "Where they were let go, not at the cursor: \(session.text)")
        XCTAssertTrue(session.text.contains("![[Hills.jpg]]"), "The picture is shown: \(session.text)")
    }

    /// UIKit asks the editor about a dropped character as about a typed one, which could run a math snippet or, as here,
    /// close a bracket (HUNT-832). Longer text is UIKit's to insert.
    func testADroppedCharacterGoesInAsItIsWhereLetGo() async throws {
        let (session, editor) = try await openEditor(noteText: "Trip\nEnd\n")
        editor.selectedRange = NSRange(location: 0, length: 0)
        editor.incomingDropLocation = ("Trip" as NSString).length
        let pasteDelegate = try XCTUnwrap(editor.pasteDelegate)
        let character = DroppedTextItem(NSItemProvider(object: "[" as NSString)), words = DroppedTextItem(NSItemProvider(object: "two words" as NSString))
        for item in [character, words] { pasteDelegate.textPasteConfigurationSupporting?(editor, transform: item) }

        try await waitUntil("both items are answered") { character.result != .none && words.result != .none && session.text.contains("[") }
        XCTAssertEqual(character.result, .noResult)
        XCTAssertEqual(words.result, .defaultResult)
        XCTAssertEqual(session.text, "Trip[\nEnd\n")
    }

    /// Let go on a drawn table, whose source is hidden under it, texts and pictures went into one of its rows (HUNT-521).
    func testWhatIsDroppedOnADrawnTableLandsBelowIt() async throws {
        let table = "| a | b |\n| --- | --- |\n| 1 | 2 |"
        let original = "Trip\n\n\(table)\n\nEnd\n"
        let (session, editor) = try await openEditor(noteText: original, viewMode: .livePreview)
        let coordinator = try XCTUnwrap(editor.textDropDelegate as? NativeMarkdownEditor.Coordinator)
        let tableRange = (original as NSString).range(of: table)
        let isTableDrawn = { coordinator.concealedEntries(in: editor).contains { entry in entry.range.location == tableRange.location } }
        try await waitUntil("the table is drawn", isTableDrawn)
        let link = NSItemProvider(object: URL(string: "https://example.org/thermodynamics")! as NSURL)
        for (providers, inserted) in [([NSItemProvider(object: "First" as NSString), NSItemProvider(object: "Second" as NSString)], "First\nSecond"),
                                      ([link], "https://example.org/thermodynamics")] {
            coordinator.noteDrop(at: NSMaxRange(tableRange) - 2, isOwnText: false, in: editor)
            let items = providers.map { provider in DroppedTextItem(provider) }
            for item in items { coordinator.textPasteConfigurationSupporting(editor, transform: item) }
            coordinator.endIncomingDrop()

            XCTAssertEqual(items.map(\.result), Array(repeating: .noResult, count: items.count), "UIKit puts nothing into the table's source.")
            try await waitUntil("the text is below the table") { session.text == "Trip\n\n\(table)\n\n\(inserted)\n\nEnd\n" }
            editor.undoManager?.undo()
            try await waitUntil("one undo takes it away") { session.text == original && isTableDrawn() }
        }

        let photo = NSItemProvider()
        let photoData = try XCTUnwrap(picture(color: .systemRed).jpegData(compressionQuality: 0.8))
        photo.registerDataRepresentation(forTypeIdentifier: UTType.jpeg.identifier, visibility: .all) { completion in
            completion(photoData, nil)
            return nil
        }
        photo.suggestedName = "IMG_0007"
        coordinator.noteDrop(at: tableRange.location + 3, isOwnText: false, in: editor)
        coordinator.textPasteConfigurationSupporting(editor, transform: DroppedTextItem(photo))
        coordinator.endIncomingDrop()
        try await waitUntil("the picture is embedded") { session.text.contains("![[") }
        XCTAssertTrue(session.text.hasPrefix("Trip\n\n\(table)\n\n![["), "Set apart from the table by a blank line: \(session.text)")
        XCTAssertTrue(session.text.hasSuffix("End\n"))
    }

    func testSeveralCopiedPhotosPasteAsSeveralPictures() async throws {
        let (session, editor) = try await openEditor(noteText: "Board\n")
        let first = try XCTUnwrap(picture(color: .systemOrange).pngData())
        let second = try XCTUnwrap(picture(color: .systemPurple).pngData())
        UIPasteboard.general.setItems([[UTType.png.identifier: first], [UTType.png.identifier: second]])
        defer { UIPasteboard.general.items = [] }
        editor.selectedRange = NSRange(location: (session.text as NSString).length, length: 0)

        editor.paste(nil)

        try await waitUntil("both pictures in the note") { session.text.components(separatedBy: "![[").count == 3 }
        let embedded = embeddedNames(in: session.text)
        XCTAssertEqual(embedded.count, 2)
        XCTAssertEqual(Set(embedded).count, 2, "Two files, not one picture twice: \(embedded)")
        XCTAssertEqual(embedded.compactMap { name in try? Data(contentsOf: vaultRoot.appendingPathComponent(name)) }, [first, second],
                       "The pictures keep their order and their bytes.")
    }

    /// A live view copied from a PDF carries its picture for pages, which a note must not take in its place.
    func testACopiedLiveViewIsPastedInANoteAsTheLiveView() async throws {
        let (session, editor) = try await openEditor(noteText: "Read\n")
        let embed = "![[Slides.pdf#page=1&rect=72,704,194,731|Slides, p.1]]"
        LassoPasteboard.copyLiveView(embed, picture: picture(color: .systemOrange))
        defer { UIPasteboard.general.items = [] }
        editor.selectedRange = NSRange(location: (session.text as NSString).length, length: 0)
        XCTAssertTrue(LassoPasteboard.hasPicture)

        editor.paste(nil)

        try await waitUntil("the live view") { session.text.contains("![[") }
        XCTAssertTrue(session.text.hasSuffix(embed), "The live view and no picture: \(session.text)")
    }

    func testAWebLinkDroppedStaysALink() async throws {
        let (session, editor) = try await openEditor(noteText: "Read\n")
        editor.selectedRange = NSRange(location: (session.text as NSString).length, length: 0)
        editor.paste(itemProviders: [NSItemProvider(object: URL(string: "https://example.org/thermodynamics")! as NSURL)])
        try await waitUntil("the link is inserted") { session.text.contains("https://example.org/thermodynamics") }
        XCTAssertFalse(session.text.contains("![["))
    }

    /// The note was left while a plugin was still asked about the drop: nothing was inserted, and nobody was told.
    func testADropReadAfterItsNoteWasLeftGoesIntoThatNote() async throws {
        let (session, editor) = try await openEditor(noteText: "Trip\n")
        let photo = NSItemProvider()
        let jpegData = try XCTUnwrap(picture(color: .systemGreen).jpegData(compressionQuality: 0.8))
        photo.registerDataRepresentation(forTypeIdentifier: UTType.jpeg.identifier, visibility: .all) { completion in
            completion(jpegData, nil)
            return nil
        }
        photo.suggestedName = "IMG_0007"
        var answer: CheckedContinuation<Bool, Never>?
        editor.offerDropToPlugins = { _, _ in await withCheckedContinuation { continuation in answer = continuation } }
        editor.selectedRange = NSRange(location: 5, length: 0)
        editor.paste(itemProviders: [NSItemProvider(object: "Dropped text" as NSString), photo])
        try await waitUntil("the plugin is asked") { answer != nil }

        window?.rootViewController = nil
        try await waitUntil("the editor leaves the screen") { !session.isEditorAttached }
        answer?.resume(returning: false)

        try await waitUntil("the text and the picture are in the note") { session.text.contains("Dropped text") && session.text.contains("![[") }
        XCTAssertEqual(embeddedNames(in: session.text), ["IMG_0007.jpg"])
        XCTAssertTrue(session.text.hasPrefix("Trip\n"), session.text)
    }

    // MARK: Fixtures

    private func fileAddressProvider(_ location: URL) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier, visibility: .all) { completion in
            completion(location.dataRepresentation, nil)
            return nil
        }
        return provider
    }

    private func picture(color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
    }

    /// Another app's files, outside the vault.
    private func temporaryFolder() throws -> URL {
        try TemporaryVault.make(prefix: "NoteDroppedPicturesSources", for: self).root
    }

    private func embeddedNames(in text: String) -> [String] {
        text.components(separatedBy: "![[").dropFirst().compactMap { part in part.components(separatedBy: "]]").first }
    }

    // MARK: Hosting

    private func openEditor(noteText: String, viewMode: NoteViewMode = .source,
                            otherFiles: [String: String] = [:]) async throws -> (MarkdownSession, MarkdownTextView) {
        var files = otherFiles
        files["Trip.md"] = noteText
        let directory = try TemporaryVault.make(prefix: "NoteDroppedPictures", files: files, for: self).root
        vaultRoot = directory
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        workspace.index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        let path = try VaultPath("Trip.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = viewMode

        let controller = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window

        try await waitUntil { self.editors(in: controller.view).contains { editor in editor.text == session.text && editor.bounds.width > 0 } }
        let editor = try XCTUnwrap(editors(in: controller.view).first { editor in editor.text == session.text })
        editor.becomeFirstResponder()
        return (session, editor)
    }

    private func editors(in view: UIView) -> [MarkdownTextView] {
        view.subviews.flatMap { child in ((child as? MarkdownTextView).map { [$0] } ?? []) + editors(in: child) }.filter { editor in editor.window != nil }
    }
}
#endif
