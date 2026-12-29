/**
 * File: PropertyPicturePickerHostedTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: The picture picker of a note's property on the iPhone and the iPad: opened from the row, a tap links a
 *              picture, several go into a list at once, and Type Instead gives the text field.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Asked for 2026-12-28: "when it's empty, you need to show everything, starting with the things already in set file … or an
/// option to get something from the photo library".
@MainActor
final class PropertyPicturePickerHostedTests: SettingsHostedTestCase {
    /// More pictures than a page of the picker reads.
    private static let pictureCount = 150
    private var controller: UIViewController!
    private var workspace: WorkspaceModel!

    override func tearDown() async throws {
        controller = nil
        workspace = nil
        try await super.tearDown()
    }

    func testATapInThePickerLinksThePictureInAnEmptyCover() async throws {
        let session = try await openNote(properties: "cover:")
        try await openPicker(byTapping: "Choose Picture")
        for title in ["Photo Library", "Files", "Type Instead", "In This Note", "All Pictures"] { _ = try await element(named: title) }
        // Photos of the note first, in reading order; then the vault's, the newest first.
        let shown = shownPictures()
        XCTAssertEqual(Array(shown.prefix(2)), ["IMG_0007.png", "IMG_0003.png"])
        XCTAssertEqual(shown.dropFirst(2).first, "IMG_0149.png")
        attachWhatIsOnScreen(in: controller, named: "The picture picker")
        try await activate("IMG_0149.png")
        try await waitUntil("the picture is linked", timeoutSeconds: 10) { session.propertyValue(of: "cover") == .text("[[IMG_0149.png]]") }
        try await waitUntil("the picker has gone", timeoutSeconds: 10) { self.elementShown { object in object.accessibilityLabel == "All Pictures" } == nil }
        XCTAssertTrue(session.text.contains("![[IMG_0007.png]]"), "The note's text stays as it was.")
        _ = try await element(named: "IMG_0149.png") // The row shows the picture's link.
        attachWhatIsOnScreen(in: controller, named: "The cover after the choice")
    }

    func testSeveralPicturesGoIntoAListAtOnce() async throws {
        let session = try await openNote(properties: "photos:\n  - \"[[IMG_0003.png]]\"")
        if isPhone { try await activateRow(of: "photos", in: session) }
        try await openPicker(byTapping: "Add Pictures")
        let linked = try await element("the picture the list has") { object in
            object.accessibilityLabel == "IMG_0003.png" && object.accessibilityValue == "In the property"
        }
        XCTAssertTrue(linked.accessibilityActivate())
        for name in ["IMG_0149.png", "IMG_0148.png"] {
            let picture = try await element(name) { object in object.accessibilityLabel == name }
            XCTAssertTrue(picture.accessibilityActivate())
        }
        XCTAssertEqual(session.propertyValue(of: "photos"), .list(["[[IMG_0003.png]]"]), "Nothing is written while pictures are ticked.")
        let add = try await element(named: "Add 2")
        attachWhatIsOnScreen(in: controller, named: "Two pictures ticked")
        XCTAssertTrue(add.accessibilityActivate())
        try await waitUntil("both are linked", timeoutSeconds: 10) {
            session.propertyValue(of: "photos") == .list(["[[IMG_0003.png]]", "[[IMG_0149.png]]", "[[IMG_0148.png]]"])
        }
    }

    func testThePickerReadsTheNextPageAsItIsScrolled() async throws {
        _ = try await openNote(properties: "cover:")
        try await openPicker(byTapping: "Choose Picture")
        _ = try await element(named: "IMG_0149.png")
        let grid = try XCTUnwrap(try pickerScrollView())
        try await waitUntil("the oldest picture", timeoutSeconds: 30, pollingIntervalSeconds: 0.1) {
            grid.setContentOffset(CGPoint(x: 0, y: min(grid.contentOffset.y + 400, grid.contentSize.height - grid.bounds.height)), animated: false)
            return self.elementShown { object in object.accessibilityLabel == "IMG_0000.png" } != nil
        }
        attachWhatIsOnScreen(in: controller, named: "The end of the vault's pictures")
    }

    func testTypeInsteadGivesTheFieldWithTheKeyboard() async throws {
        let session = try await openNote(properties: "cover:")
        try await openPicker(byTapping: "Choose Picture")
        try await activate("Type Instead")
        var found: UITextField?
        try await waitUntil("the property's field has the keyboard", timeoutSeconds: 10) {
            found = self.textFields(in: self.controller.view).first(where: \.isFirstResponder)
            return found != nil
        }
        let field = try XCTUnwrap(found)
        for character in "https://example.com/a.jpg" { field.insertText(String(character)) }
        field.resignFirstResponder()
        try await waitUntil("the address is written", timeoutSeconds: 10) { session.propertyValue(of: "cover") == .text("https://example.com/a.jpg") }
    }

    /// The newest pictures are usually the ones just put into the note: shown twice at once, they ended "All Pictures" there.
    func testTheNotesOwnPicturesAreAmongAllPicturesToo() async throws {
        _ = try await openNote(properties: "cover:", picturesInText: ["IMG_0148.png", "IMG_0146.png"])
        try await openPicker(byTapping: "Choose Picture")
        _ = try await element(named: "IMG_0149.png")
        XCTAssertEqual(Array(shownPictures().prefix(7)), ["IMG_0148.png", "IMG_0146.png"] + (145...149).reversed().map { number in "IMG_0\(number).png" })
        attachWhatIsOnScreen(in: controller, named: "The note's pictures in both places")
    }

    func testClosingThePickerLeavesTheNoteAsItWas() async throws {
        let session = try await openNote(properties: "cover:")
        let text = session.text
        try await openPicker(byTapping: "Choose Picture")
        try await activate("Cancel")
        try await waitUntil("the picker has gone", timeoutSeconds: 10) { self.elementShown { object in object.accessibilityLabel == "All Pictures" } == nil }
        XCTAssertNil(session.propertyPictures.pick)
        XCTAssertEqual(session.text, text)
        _ = try await element(named: "Choose Picture")
    }

    /// The photo library takes the picker's place, on a phone after its sheet has closed.
    func testThePhotoLibraryOpensAfterThePicker() async throws {
        let session = try await openNote(properties: "cover:")
        try await openPicker(byTapping: "Choose Picture")
        try await activate("Photo Library")
        try await waitUntil("the photo library", timeoutSeconds: 20) {
            session.propertyPictures.source == .photos && (self.window?.subviews.count ?? 0) > 1
                && self.elementShown { object in object.accessibilityLabel == "All Pictures" } == nil
        }
        // The library itself is another process's view: what shows is that it stays open.
        try await expectThroughout(seconds: 1, "the photo library stays") { session.propertyPictures.source == .photos }
        attachWhatIsOnScreen(in: controller, named: "The photo library")
        controller.dismiss(animated: false)
    }

    /// The phone's Add Property opens the picker at once for a name that holds pictures; closed without a choice, the
    /// property goes again as one whose field is left empty does.
    func testAPropertyJustAddedOnThePhoneOpensThePicker() async throws {
        guard isPhone else { return } // The iPad's and the Mac's panel puts no keyboard on a new property.
        let session = try await openNote(properties: "source: Notebook")
        session.propertyEntry.requestValue(of: "cover")
        session.text = session.text.replacingOccurrences(of: "source: Notebook\n", with: "source: Notebook\ncover:\n")
        _ = try await element(named: "All Pictures")
        XCTAssertEqual(session.propertyPictures.pick, PropertyPicturePick(key: "cover", takesSeveral: false))
        try await activate("Cancel")
        try await waitUntil("the empty property has gone", timeoutSeconds: 10) { session.propertyValue(of: "cover") == nil }
        XCTAssertEqual(session.propertyValue(of: "source"), .text("Notebook"))
    }

    // MARK: Helpers

    private func element(named title: String) async throws -> NSObject {
        try await element(title) { object in object.accessibilityLabel == title }
    }

    private func element(_ description: String, matching matches: @escaping (NSObject) -> Bool) async throws -> NSObject {
        var found: NSObject?
        try await waitUntil(description, timeoutSeconds: 10) {
            found = self.elementShown(matching: matches)
            return found != nil
        }
        if found == nil { attachWhatIsOnScreen(in: controller, named: description) }
        return try XCTUnwrap(found)
    }

    /// Looked for in the window, front first: the row in the note's text view shows the popover of the iPad, which the
    /// page's controller does not know of.
    private func elementShown(matching matches: (NSObject) -> Bool) -> NSObject? {
        for view in (window?.subviews ?? []).reversed() {
            if let found = accessibilityElements(in: view).first(where: matches) { return found }
        }
        return nil
    }

    private func activate(_ title: String) async throws {
        let element = try await element(named: title)
        XCTAssertTrue(element.accessibilityActivate(), title)
    }

    private func openPicker(byTapping title: String) async throws {
        try await activate(title)
        _ = try await element(named: "All Pictures")
    }

    private func activateRow(of key: String, in session: MarkdownSession) async throws {
        _ = try await element(named: key)
        session.propertyEntry.activateRow(key)
    }

    private func shownPictures() -> [String] {
        guard let picker = window?.subviews.last else { return [] }
        return accessibilityElements(in: picker).compactMap(\.accessibilityLabel).filter { label in label.hasPrefix("IMG_") }
    }

    private func pickerScrollView() throws -> UIScrollView? {
        try scrollViews(in: XCTUnwrap(window?.subviews.last)).max { left, right in left.contentSize.height < right.contentSize.height }
    }

    /// The note in its pane in Live Preview, with two of the vault's photos in its text; the photos have different sizes.
    private func openNote(properties: String, picturesInText: [String] = ["IMG_0007.png", "IMG_0003.png"]) async throws -> MarkdownSession {
        let embeds = picturesInText.map { name in "![[\(name)]]\n\n" }.joined()
        let text = "---\n" + properties + "\n---\n# Trip\n\n" + embeds + String(repeating: "A line of the trip.\n\n", count: 20)
        let vault = try TemporaryVault.make(prefix: "PropertyPicturePicker", files: ["Trip.md": text], for: self).root
        let attachments = vault.appendingPathComponent("Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: attachments, withIntermediateDirectories: true)
        for number in 0..<Self.pictureCount {
            let size = number.isMultiple(of: 2) ? CGSize(width: 120, height: 90) : CGSize(width: 90, height: 120)
            let picture = UIGraphicsImageRenderer(size: size).pngData { context in
                UIColor(hue: CGFloat(number) / CGFloat(Self.pictureCount), saturation: 0.6, brightness: 0.9, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            let location = attachments.appendingPathComponent(String(format: "IMG_%04d.png", number))
            try picture.write(to: location)
            let modified = Date(timeIntervalSinceNow: Double(number - Self.pictureCount) * 60)
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: location.path)
        }
        workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed", timeoutSeconds: 30) { self.workspace.indexScan.hasFinished }
        let path = try VaultPath("Trip.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        controller = try host(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }.environment(\.vaultRoot, workspace.folderAccess?.root))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        try await openPropertiesPanel(in: controller, showing: String(properties.prefix { character in character != ":" }))
        return session
    }
}
#endif
