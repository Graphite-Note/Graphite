/**
 * File: FileListAfterFirstFileHostedTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: A window left on a note comes up with it before its hidden file list is made, on the iPhone under the note
 *              and on the iPad held upright; the list is there soon after, and at once when it is asked for.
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

/// The vault is made up; nothing here plays sound.
@MainActor
final class FileListAfterFirstFileHostedTests: SettingsHostedTestCase {
    /// A window opened on a vault whose last one was left on a note, as after a relaunch: the note is not read yet.
    private func relaunch() async throws -> (WorkspaceModel, UIViewController) {
        let vault = try TemporaryVault.make(prefix: "FileListAfterFirstFile", files: ["Left here.md": "# Left here\n\nText.\n", "Recipes/Soup.md": "# Soup\n"],
                                            for: self).root
        device.defaults.set(SidebarPanel.files.rawValue, forKey: SidebarPanelSettingKey.panel)
        let windowBefore = device.makeWorkspace()
        try await windowBefore.openFolderAsVault(vault)
        await windowBefore.open(try VaultPath("Left here.md"))
        await windowBefore.saveAndLetGoOfClosedWindow()

        let workspace = device.makeWorkspace()
        await workspace.restoreVault()
        XCTAssertTrue(workspace.documentsOnTheirWay.isFileListHeldBack, "The window waits for its note.")
        let size = isPhone ? CGSize(width: 402, height: 874) : CGSize(width: 834, height: 1_194)
        let controller = try host(GraphiteRootView(workspace: workspace), size: size, horizontalSizeClass: isPhone ? .compact : .regular)
        return (workspace, controller)
    }

    /// A request is heard once the window has drawn, as every one of a person is.
    private func waitUntilTheWindowHasDrawn(_ workspace: WorkspaceModel) async throws {
        _ = await FrameRecorder.record { frame in frame < 2 }
        XCTAssertTrue(workspace.documentsOnTheirWay.isFileListHeldBack, "The list still waits.")
    }

    func testTheNoteShowsFirstAndTheListIsThereWhenItIsAskedFor() async throws {
        let (workspace, controller) = try await relaunch()
        try await waitUntil("the note shows", timeoutSeconds: 15) { self.window.map { window in ReleaseVaultViews.noteTextView(in: window) != nil } ?? false }
        XCTAssertEqual(workspace.selection?.rawValue, "Left here.md")
        try await waitUntil("the list waits no longer", timeoutSeconds: 15) { !workspace.documentsOnTheirWay.isFileListHeldBack }

        workspace.fileRevealRequest = FileRevealRequest(path: try VaultPath("Left here.md"), showsHiddenSidebar: true)
        _ = try await element(in: controller, "the folder's row") { object in object.accessibilityLabel == "Recipes" }
    }

    /// A list made at the moment it is asked for takes the request and clears it, now and then before the window read it.
    func testTheListComesWhenItsRequestIsClearedAtOnce() async throws {
        let (workspace, controller) = try await relaunch()
        try await waitUntil("the list waits no longer", timeoutSeconds: 15) { !workspace.documentsOnTheirWay.isFileListHeldBack }

        workspace.fileRevealRequest = FileRevealRequest(path: try VaultPath("Left here.md"), showsHiddenSidebar: true)
        workspace.fileRevealRequest = nil
        _ = try await element(in: controller, "the folder's row") { object in object.accessibilityLabel == "Recipes" }
    }

    /// As an iPad starts: the note was read with the vault while the window was made.
    func testAWindowGivenItsNoteAtFirstDrawsItWithNoEmptyPageBefore() async throws {
        let vault = try TemporaryVault.make(prefix: "NoteAtFirst", files: ["Left here.md": "# Left here\n\nText.\n"], for: self).root
        let windowBefore = device.makeWorkspace()
        try await windowBefore.openFolderAsVault(vault)
        await windowBefore.open(try VaultPath("Left here.md"))
        await windowBefore.saveAndLetGoOfClosedWindow()

        let services = device.makeServices()
        let knownVault = try XCTUnwrap(services.vaultLibrary.list.mostRecentlyOpened)
        let reading = LastVaultReading(vaultIdentifier: knownVault.id)
        await reading.read(knownVault, updatesLinksWhenKeyIsAbsent: false)
        await reading.readFrontNote(of: knownVault, layoutData: services.defaults.data(forKey: WorkspaceModel.tabLayoutKey(for: knownVault.id)),
                                    drafts: services.unsavedDrafts)
        let workspace = device.makeWorkspace(vaultAtFirst: LastVaultReading.InWindow(reading: reading, tabs: .vaultsLast))
        let size = isPhone ? CGSize(width: 402, height: 874) : CGSize(width: 834, height: 1_194)
        let controller = try host(GraphiteRootView(workspace: workspace), size: size, horizontalSizeClass: isPhone ? .compact : .regular)
        controller.view.layoutIfNeeded()
        let note = try XCTUnwrap(window.flatMap { window in ReleaseVaultViews.noteTextView(in: window) }, "The first layout has the note.")
        XCTAssertTrue(note.text.contains("Left here"))
        XCTAssertTrue(workspace.documentsOnTheirWay.isFileListHeldBack || !isPhone)
    }

    /// The list itself, in place of one that says when it is made.
    func testNothingOfTheListIsMadeWhileItWaits() async throws {
        final class Making { var count = 0 }
        struct List: View {
            let making: Making
            var body: some View {
                making.count += 1
                return Color.clear
            }
        }
        let documents = DocumentsOnTheirWay(clock: LiveApplicationClock())
        let making = Making()
        documents.waitForFile(ofRestoredTab: UUID())
        _ = try host(FileListAfterFirstFile(documentsOnTheirWay: documents, isOutOfSight: true, title: "Files", fileList: List(making: making)))
        _ = await FrameRecorder.record { frame in frame < 10 }
        XCTAssertTrue(documents.isFileListHeldBack)
        XCTAssertEqual(making.count, 0, "It waits for the file.")
        documents.showFileList()
        try await waitUntil("the list is made", timeoutSeconds: 15) { making.count > 0 }

        // One that is in sight waits for nothing.
        let otherDocuments = DocumentsOnTheirWay(clock: LiveApplicationClock())
        let otherMaking = Making()
        otherDocuments.waitForFile(ofRestoredTab: UUID())
        _ = try host(FileListAfterFirstFile(documentsOnTheirWay: otherDocuments, isOutOfSight: false, title: "Files", fileList: List(making: otherMaking)))
        try await waitUntil("the list in sight is made", timeoutSeconds: 15) { otherMaking.count > 0 }
        XCTAssertFalse(otherDocuments.isFileListHeldBack)
    }

    func testASearchAskedForWhileTheListWaitsShowsTheListWithItsField() async throws {
        guard isPhone else { return }
        let (workspace, controller) = try await relaunch()
        try await waitUntilTheWindowHasDrawn(workspace)
        workspace.searchFocusRequest += 1
        try await waitUntil("the search field has the keyboard", timeoutSeconds: 15) {
            guard let window = self.window else { return false }
            return self.textFields(in: window).contains { field in field.isFirstResponder }
        }
        XCTAssertFalse(workspace.documentsOnTheirWay.isFileListHeldBack)
        XCTAssertNotNil(find(in: controller) { object in object.accessibilityLabel == "Recipes" || object.accessibilityLabel == "Tags" }, "The list is in front.")
    }

    func testAPluginsViewAskedForWhileTheListWaitsIsChosenInTheSidebar() async throws {
        let (workspace, controller) = try await relaunch()
        try await waitUntilTheWindowHasDrawn(workspace)
        XCTAssertTrue(workspace.isWindowOfItsPlugins)
        workspace.communityPlugins.sidebarViewRequest = CommunityPluginSidebarRequest(viewIdentifier: "leaf-1")
        try await waitUntil("the view is chosen", timeoutSeconds: 15) { workspace.sidePanels.pluginView?.identifier == "leaf-1" }
        try await waitUntil("the sidebar is there", timeoutSeconds: 15) { !workspace.documentsOnTheirWay.isFileListHeldBack }
        XCTAssertNotNil(controller.viewIfLoaded?.window)
    }
}
#endif
