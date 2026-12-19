/**
 * File: NoteDroppedPicturesHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Several photos dropped or pasted into a note on the iPhone become pictures in the vault's attachment
 *              folder, embedded one after another in their order, never the address of their files, in the hosted
 *              workspace.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 19/12/2026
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

    func testAWebLinkDroppedStaysALink() async throws {
        let (session, editor) = try await openEditor(noteText: "Read\n")
        editor.selectedRange = NSRange(location: (session.text as NSString).length, length: 0)
        editor.paste(itemProviders: [NSItemProvider(object: URL(string: "https://example.org/thermodynamics")! as NSURL)])
        try await waitUntil("the link is inserted") { session.text.contains("https://example.org/thermodynamics") }
        XCTAssertFalse(session.text.contains("![["))
    }

    // MARK: Fixtures

    /// An item of a drop as UIKit's text drop hands it to the paste delegate, which records what it was told to insert.
    private final class DroppedTextItem: NSObject, UITextPasteItem {
        enum Result: Equatable { case none, string, attributedString, attachment, noResult, defaultResult }

        let itemProvider: NSItemProvider
        private(set) var result = Result.none
        var localObject: Any? { nil }
        var defaultAttributes: [NSAttributedString.Key: Any] { [:] }

        init(_ provider: NSItemProvider) {
            itemProvider = provider
        }

        func setResult(string: String) { result = .string }
        func setResult(attributedString: NSAttributedString) { result = .attributedString }
        func setResult(attachment: NSTextAttachment) { result = .attachment }
        func setNoResult() { result = .noResult }
        func setDefaultResult() { result = .defaultResult }
    }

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

    private func openEditor(noteText: String) async throws -> (MarkdownSession, MarkdownTextView) {
        let directory = try TemporaryVault.make(prefix: "NoteDroppedPictures", files: ["Trip.md": noteText], for: self).root
        vaultRoot = directory
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        workspace.index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        let path = try VaultPath("Trip.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .source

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
