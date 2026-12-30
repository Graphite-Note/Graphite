/**
 * File: OwnLinkOpeningMacTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The guide's buttons and the `graphite://` links written in a note open in the copy of Graphite that shows
 *              them, never in the one macOS prefers; a web address still goes to the browser.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 30/12/2026
 */

#if os(macOS)
import AppKit
import ObjectiveC
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteFixtures
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class OwnLinkOpeningMacTests: XCTestCase {
    /// What was asked of the workspace, which opens nothing during these tests.
    private var openedInAnApplication: [(links: [URL], application: URL)] = []
    private var openedBySystem: [URL] = []

    override func setUp() async throws {
        openedInAnApplication = []
        openedBySystem = []
        let opensWithApplication = try XCTUnwrap(class_getInstanceMethod(NSWorkspace.self, NSSelectorFromString("openURLs:withApplicationAtURL:configuration:completionHandler:")))
        let recordsApplication: @convention(block) (NSWorkspace, NSArray, NSURL, NSWorkspace.OpenConfiguration, AnyObject?) -> Void = { [weak self] _, links, application, _, _ in
            self?.openedInAnApplication.append((links.compactMap { link in link as? URL }, application as URL))
        }
        let systemsOpeningWithApplication = method_setImplementation(opensWithApplication, imp_implementationWithBlock(recordsApplication))
        let opens = try XCTUnwrap(class_getInstanceMethod(NSWorkspace.self, NSSelectorFromString("openURL:")))
        let recordsSystem: @convention(block) (NSWorkspace, NSURL) -> Bool = { [weak self] _, link in
            self?.openedBySystem.append(link as URL)
            return true
        }
        let systemsOpening = method_setImplementation(opens, imp_implementationWithBlock(recordsSystem))
        addTeardownBlock { @MainActor in
            method_setImplementation(opensWithApplication, systemsOpeningWithApplication)
            method_setImplementation(opens, systemsOpening)
        }
    }

    private func assertOpenedHere(_ address: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(openedInAnApplication.map { opening in opening.links.map(\.absoluteString) }, [[address]], file: file, line: line)
        XCTAssertEqual(openedInAnApplication.first?.application, Bundle.main.bundleURL, "This copy, by its place on disk.", file: file, line: line)
        XCTAssertEqual(openedBySystem, [], "macOS chooses no copy.", file: file, line: line)
    }

    /// The guide on the device, as its download leaves it.
    private func libraryWithTheGuide() throws -> AddOnLibrary {
        let folders = try TemporaryVault.make(prefix: "OwnLinkOpening", for: self).root
        let device = try IsolatedDeviceState.make(prefix: "OwnLinkOpening", for: self)
        let pack = try XCTUnwrap(GuideVaultPack.pack(for: .current, on: .current))
        let applicationFolders = ApplicationFolders.temporary(below: folders)
        let packFolder = try AddOnPackStore.inApplicationSupport(applicationFolders.applicationSupportFolder).folder(of: pack)
        try FileManager.default.createDirectory(at: packFolder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: FixtureFolders.guideVault(ofDevice: GuideDevice.current.name), to: packFolder)
        try Data(pack.revision.utf8).write(to: packFolder.appendingPathComponent(GuideVaultCopy.packMarkerFileName))
        return AddOnLibrary(packs: [pack], applicationFolders: applicationFolders, session: URLSession(configuration: .ephemeral),
                            includedCopies: AddOnIncludedCopies(defaults: device.preferences, makeTagAccess: nil))
    }

    func testTheGuidesButtonOpensItInTheCopyThatShowsTheButton() async throws {
        HostedAccessibility.turnOn(for: self)
        var openedThroughSwiftUI: [URL] = []
        var closings = 0
        let button = GuideVaultButton(title: "See It in the Guide Vault", note: "5 Connecting notes/Bases", didOpen: { closings += 1 })
            .environment(try libraryWithTheGuide())
            .environment(\.openURL, OpenURLAction { link in
                openedThroughSwiftUI.append(link)
                return .handled
            })
        let hosting = NSHostingView(rootView: button.frame(width: 400, height: 120))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = hosting
        window.showInvisibly()

        var guideButton: HostedAccessibilityElement?
        try await waitUntil("the button is there") {
            guideButton = HostedAccessibility.elements(in: hosting).first { element in element.isButton && element.label == "See It in the Guide Vault" }
            return guideButton != nil
        }
        try XCTUnwrap(guideButton).press()

        try await waitUntil("the button opens the guide") { !self.openedInAnApplication.isEmpty || !self.openedBySystem.isEmpty || !openedThroughSwiftUI.isEmpty }
        assertOpenedHere(try XCTUnwrap(VaultURI.guideLink(to: "5 Connecting notes/Bases")).absoluteString)
        XCTAssertEqual(openedThroughSwiftUI, [], "SwiftUI's own way gives the link to the copy macOS prefers.")
        XCTAssertEqual(closings, 1)
    }

    /// `Start here` ends with "Open the iPad's guide". In the reading view and in Live Preview's callouts a click on it did
    /// nothing: every `graphite://` link was taken for one the reading view makes itself (2026-12-30).
    func testTheGuidesLinkToAnotherDevicesGuideIsFollowedInTheReadingView() throws {
        var navigations: [String] = []
        let action = ObsidianMarkdownText.linkAction(root: URL(fileURLWithPath: "/"), navigate: { target, _ in navigations.append(target) }, scrollToHeading: nil)
        action(try XCTUnwrap(URL(string: "graphite://guide?device=ipad")))
        assertOpenedHere("graphite://guide?device=ipad")

        action(try XCTUnwrap(URL(string: GraphiteOpenLink.markdownDestination(target: "Recipes"))))
        XCTAssertEqual(navigations, ["Recipes"], "The reading view's own link to a note stays in the window.")
        action(try XCTUnwrap(URL(string: "graphite://open?zoom=..%2Foutside.png")))
        XCTAssertEqual(openedInAnApplication.count, 1, "One of its own links that leads nowhere opens nothing.")
    }

    /// A note may come from someone else: a tap in it must not write in the vault.
    func testALinkThatWritesIsNotFollowedInTheReadingView() throws {
        let action = ObsidianMarkdownText.linkAction(root: URL(fileURLWithPath: "/"), navigate: { _, _ in }, scrollToHeading: nil)
        for link in ["graphite://new?file=Thesis&content=x&overwrite=true", "graphite://new?name=Idea", "graphite://daily?content=x&append=true",
                     "graphite://some-plugin?run=1"] {
            action(try XCTUnwrap(URL(string: link)))
        }
        XCTAssertEqual(openedInAnApplication.count, 0)
        XCTAssertEqual(openedBySystem, [])
        action(try XCTUnwrap(URL(string: "graphite://search?query=Lausanne")))
        assertOpenedHere("graphite://search?query=Lausanne")
    }

    func testALinkInTheEditorOpensHereWhenItIsGraphitesAndInTheBrowserWhenItIsNot() throws {
        NSWorkspace.shared.followLink(try XCTUnwrap(URL(string: "graphite://open?vault=Notes&file=Recipes")))
        assertOpenedHere("graphite://open?vault=Notes&file=Recipes")
        let webAddress = try XCTUnwrap(URL(string: "https://example.com/page"))
        NSWorkspace.shared.followLink(webAddress)
        XCTAssertEqual(openedBySystem, [webAddress])
        XCTAssertEqual(openedInAnApplication.count, 1)
    }

    /// File › Import from Another App…, chosen in the menu the Mac's menu bar shows.
    func testTheFileMenusImportFromAnotherAppOpensItsSheet() async throws {
        let vault = try TemporaryVault.make(prefix: "FileMenuImport", files: ["Note.md": "x"], for: self).root
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        _ = NSApplication.shared // A menu item runs no action without it.
        let menu = NSHostingMenu(rootView: workspace.fileMenuOpeningItems(window: nil, offers: workspace.preferences.isEnabled, shortcut: { _ in nil }))
        menu.update()
        let itemIndex = try XCTUnwrap(menu.items.firstIndex { item in item.title == "Import from Another App…" }, "\(menu.items.map(\.title))")
        XCTAssertNil(workspace.noteAppImportChoice)
        menu.performActionForItem(at: itemIndex)
        try await waitUntil("the sheet is asked for") { workspace.noteAppImportChoice != nil }
    }
}
#endif
