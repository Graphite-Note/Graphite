import XCTest
import GraphiteCore
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

/// "Open in New Window" and ⇧⌥⌘ on a link ask the window's scene for a window on the same
/// vault showing the file, without touching this window's tabs.
@MainActor
final class OpenInNewWindowTests: XCTestCase {
    func testOpeningInANewWindowAsksForAWindowOnTheVaultShowingTheFile() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "NewWindowVault", for: self).root.resolvingSymlinksInPath()
        try Data("text".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let tabCount = workspace.layout.allTabs.count

        let tabID = await workspace.open(try VaultPath("Lecture.md"), placement: .newWindow)

        XCTAssertNil(tabID)
        XCTAssertEqual(workspace.newWindowRequest, GraphiteWindowContent(vaultIdentifier: workspace.currentVaultIdentifier, opensFreshTabs: true, filePath: "Lecture.md"))
        XCTAssertEqual(workspace.layout.allTabs.count, tabCount, "This window's tabs stay as they were.")
        XCTAssertNil(workspace.selection)
    }

    /// HUNT-634: the new window opened the file at its start, whatever heading, block, page or view was asked for.
    func testALinkOrBookmarkOpenedInANewWindowGoesToItsHeadingThere() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let files = ["Index.md": "[[Lecture#Second part]]\n", "Lecture.md": "# First part\n\ntext\n\n# Second part\n\nmore\n"]
        let vault = try TemporaryVault.make(prefix: "NewWindowVault", files: files, for: self).root.resolvingSymlinksInPath()
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let lecture = try VaultPath("Lecture.md")
        try await waitUntil("the index is there") { workspace.index != nil }

        await workspace.follow("Lecture#Second part", from: try VaultPath("Index.md"), placement: .newWindow)

        let expectedContent = GraphiteWindowContent.showing(lecture, inVault: vaultIdentifier, atFragment: "Second part")
        XCTAssertEqual(workspace.newWindowRequest, expectedContent)
        workspace.newWindowRequest = nil
        await workspace.open(Bookmark.file(lecture, subpath: "#Second part"), placement: .newWindow)
        XCTAssertEqual(workspace.newWindowRequest, expectedContent)

        let newWindow = device.makeWorkspace()
        await newWindow.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: expectedContent.file, atFragment: expectedContent.fragment)

        XCTAssertEqual(newWindow.selection, lecture)
        XCTAssertEqual(newWindow.headingScrollRequest?.anchor, NotePreviewDocument.anchor(forHeading: "Second part"))
    }

    /// The window read its whole vault (the index, the folder's list, every settings file, the drafts, the plugins) with an empty tab
    /// before it began to read the file it was opened for.
    func testTheFileOfANewWindowIsInItsTabFromTheStart() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "NewWindowVault", files: ["Lecture.md": "text"], for: self).root.resolvingSymlinksInPath()
        let firstWindow = device.makeWorkspace()
        try await firstWindow.openFolderAsVault(vault)
        let vaultIdentifier = try XCTUnwrap(firstWindow.currentVaultIdentifier)
        let lecture = try VaultPath("Lecture.md")
        let newWindow = device.makeWorkspace()
        let shownFiles = FilesInFront(of: newWindow)

        await newWindow.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: lecture)

        XCTAssertEqual(newWindow.markdownSession?.path, lecture)
        XCTAssertEqual(shownFiles.paths.first, lecture, "The first tab the window lays out has the file.")
        XCTAssertFalse(shownFiles.paths.contains(nil), "No empty tab shows before it.")
        XCTAssertEqual(newWindow.layout.allTabs.map(\.path), [lecture], "The file opens once.")
        XCTAssertNil(newWindow.errorMessage)
        let keptLayout = try XCTUnwrap(WindowTabs.layout(in: newWindow.windowTabsToKeep(), forVault: vaultIdentifier))
        XCTAssertEqual(keptLayout.groups.flatMap(\.tabs).map(\.path), ["Lecture.md"], "A relaunch shows the file again.")
    }

    /// The window that asked for it still listed a file that another app deleted meanwhile.
    func testANewWindowForAFileThatIsGoneSaysSoOverAnEmptyTab() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "NewWindowVault", files: ["Other.md": "text"], for: self).root.resolvingSymlinksInPath()
        let firstWindow = device.makeWorkspace()
        try await firstWindow.openFolderAsVault(vault)
        await firstWindow.open(try VaultPath("Other.md"))
        let newWindow = device.makeWorkspace()

        await newWindow.openVaultOfWindow(try XCTUnwrap(firstWindow.currentVaultIdentifier), tabs: .none, showing: try VaultPath("Gone.md"))

        XCTAssertNotNil(newWindow.errorMessage)
        XCTAssertNil(newWindow.selection, "Neither the vault's last note nor any other takes its place.")
        XCTAssertEqual(newWindow.layout.allTabs.count, 1)
    }

    /// HUNT-611: the window's scene kept no tabs for a window left empty, so a relaunch showed the vault's last tabs in it.
    func testANewWindowLeftEmptyKeepsItsEmptyTabForARelaunch() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "NewWindowVault", for: self).root.resolvingSymlinksInPath()
        try Data("text".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        let firstWindow = device.makeWorkspace()
        try await firstWindow.openFolderAsVault(vault)
        await firstWindow.open(try VaultPath("Lecture.md"))
        let vaultIdentifier = try XCTUnwrap(firstWindow.currentVaultIdentifier)
        let newWindow = device.makeWorkspace()
        let changesBefore = newWindow.savedLayoutChangeCount

        await newWindow.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: nil)

        XCTAssertGreaterThan(newWindow.savedLayoutChangeCount, changesBefore, "The scene is told to keep the window's tabs.")
        let keptLayout = try XCTUnwrap(WindowTabs.layout(in: newWindow.windowTabsToKeep(), forVault: vaultIdentifier))
        XCTAssertEqual(keptLayout.groups.flatMap(\.tabs).map(\.path), [nil])
        let vaultsLastTabs = try JSONDecoder().decode(SavedTabLayout.self,
                                                      from: try XCTUnwrap(device.defaults.data(forKey: WorkspaceModel.tabLayoutKey(for: vaultIdentifier))))
        XCTAssertEqual(vaultsLastTabs.groups.flatMap(\.tabs).map(\.path), ["Lecture.md"], "The vault's own last tabs stay.")
    }

    /// HUNT-612: a plugin's view shown in a tab changes nothing of the layout, and the scene went on keeping the tab as empty.
    func testAPluginsViewShownInATabIsKeptWithTheWindow() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "PluginViewWindow", for: self).root.resolvingSymlinksInPath()
        let window = device.makeWorkspace()
        try await window.openFolderAsVault(vault)
        window.document(for: window.layout.activeTab.id).restorablePluginView = SavedTabLayout.PluginView(viewType: "board", state: "{}")
        let changesBefore = window.savedLayoutChangeCount

        window.pluginViewsDidChange()

        XCTAssertGreaterThan(window.savedLayoutChangeCount, changesBefore, "The scene is told to keep the window's tabs again.")
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let keptLayout = try XCTUnwrap(WindowTabs.layout(in: window.windowTabsToKeep(), forVault: vaultIdentifier))
        XCTAssertEqual(keptLayout.groups.first?.tabs.first?.pluginView?.viewType, "board")
    }

    func testALinkClickedWithShiftOptionCommandOpensInANewWindow() {
        XCTAssertEqual(TabPlacement.forLink(command: false, option: false, shift: false), .currentTab)
        XCTAssertEqual(TabPlacement.forLink(command: true, option: false, shift: false), .newTab)
        XCTAssertEqual(TabPlacement.forLink(command: true, option: true, shift: false), .otherGroup)
        XCTAssertEqual(TabPlacement.forLink(command: true, option: true, shift: true), .newWindow)
        XCTAssertEqual(TabPlacement.forLink(command: false, option: true, shift: true), .currentTab)
    }
}

/// The file in front of a window after each change of its tabs, from when it has a vault on.
@MainActor
private final class FilesInFront {
    private(set) var paths: [VaultPath?] = []
    private weak var workspace: WorkspaceModel?

    init(of workspace: WorkspaceModel) {
        self.workspace = workspace
        follow()
    }

    private func follow() {
        guard let workspace else { return }
        withObservationTracking { _ = workspace.layout } onChange: { [weak self] in
            // After the change, which is announced before it is made.
            Task { @MainActor in
                guard let self, let workspace = self.workspace else { return }
                if workspace.windowTabsToKeep() != nil { self.paths.append(workspace.layout.activeTab.path) }
                self.follow()
            }
        }
    }
}
