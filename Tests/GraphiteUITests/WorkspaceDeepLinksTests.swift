import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

/// `graphite://` links handled by the workspace, run against a real vault folder.
@MainActor
final class WorkspaceDeepLinksTests: XCTestCase {
    private var temporaryDirectories: [URL] = []
    private var device: IsolatedWorkspaceDevice!

    override func setUp() async throws {
        // The workspace remembers vaults in preferences and folders of its own.
        device = try IsolatedWorkspaceDevice.make(for: self)
    }

    override func tearDown() async throws {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func makeVault(files: [String: String]) throws -> URL {
        let vault = try TemporaryVault.make(prefix: "DeepLinkVault", for: self).root
        temporaryDirectories.append(vault)
        for (path, contents) in files {
            try Data(contents.utf8).write(to: vault.appendingPathComponent(path))
        }
        return vault.resolvingSymlinksInPath()
    }

    /// iPhone review, 2026-12-02: a link to the note already selected changed no selection, so the phone, with its file
    /// list in front, never showed the note. Each link that opens a file now asks for it to be shown.
    func testAnOpenLinkToTheNoteAlreadySelectedStillAsksForTheNoteToBeShown() async throws {
        let vault = try makeVault(files: ["Start here.md": "The first note.", "Other.md": "Another note."])
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Start here.md"))
        let selection = workspace.selection
        let requests = workspace.linkedFileShowRequest

        await workspace.handle(try XCTUnwrap(URL(string: "graphite://open?file=Start%20here")))

        XCTAssertEqual(workspace.selection, selection, "The note was already selected: the selection does not change.")
        XCTAssertEqual(workspace.linkedFileShowRequest, requests + 1)
        await workspace.handle(try XCTUnwrap(URL(string: "graphite://open?file=Missing")))
        XCTAssertEqual(workspace.linkedFileShowRequest, requests + 1, "A link that opens nothing asks for nothing to be shown.")
    }

    /// `C# notes` was read as the heading "notes" of a note called C.
    func testAnOpenLinkToAFileWhoseNameHoldsANumberSignOpensThatFile() async throws {
        let vault = try makeVault(files: ["C.md": "# notes\n", "C# notes.md": "Generics."])
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)

        await workspace.handle(try XCTUnwrap(URL(string: "graphite://open?file=C%23%20notes")))
        XCTAssertEqual(workspace.markdownSession?.path, try VaultPath("C# notes.md"))

        await workspace.handle(try XCTUnwrap(URL(string: "graphite://open?file=C%23other")))
        XCTAssertEqual(workspace.markdownSession?.path, try VaultPath("C.md"), "With no such file it is still a heading.")
    }

    func testReadLinkToAMissingFileDoesNotReadTheNoteThatIsOpen() async throws {
        let vault = try makeVault(files: ["Open.md": "The note that is already open."])
        let workspace = device.makeWorkspace()
        workspace.setCorePluginEnabled(.readAloud, true)
        let reader = try XCTUnwrap(workspace.readAloud)
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Open.md"))
        XCTAssertNotNil(workspace.markdownSession)
        reader.stop()

        await workspace.handle(try XCTUnwrap(URL(string: "graphite://read?file=Missing")))

        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertFalse(reader.isActive)
    }

    func testReadLinkToAnExistingNoteReadsThatNote() async throws {
        let vault = try makeVault(files: ["Open.md": "The note that is already open.", "Target.md": "The linked note."])
        let workspace = device.makeWorkspace()
        workspace.setCorePluginEnabled(.readAloud, true)
        let reader = try XCTUnwrap(workspace.readAloud)
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Open.md"))

        await workspace.handle(try XCTUnwrap(URL(string: "graphite://read?file=Target")))

        XCTAssertEqual(workspace.markdownSession?.path.rawValue, "Target.md")
        XCTAssertEqual(reader.sourceIdentifier, "Target.md")
    }

    /// BUG-SHELL-12: a note already open on the other side of the split was shown there
    /// without focus, so the link opened it and read nothing.
    func testReadLinkToANoteOpenOnTheOtherSideOfTheSplitReadsThatNote() async throws {
        let vault = try makeVault(files: ["Open.md": "The note that has focus.", "Target.md": "The linked note, open on the other side."])
        let workspace = device.makeWorkspace()
        workspace.setCorePluginEnabled(.readAloud, true)
        let reader = try XCTUnwrap(workspace.readAloud)
        try await workspace.openFolderAsVault(vault)
        let openedTabID = await workspace.open(try VaultPath("Open.md"))
        let focusedTabID = try XCTUnwrap(openedTabID)
        let otherSideTabID = await workspace.open(try VaultPath("Target.md"), placement: .otherGroup)
        XCTAssertNotNil(otherSideTabID)
        workspace.activateTab(focusedTabID)
        XCTAssertTrue(workspace.layout.isSplit)
        XCTAssertEqual(workspace.selection?.rawValue, "Open.md", "The linked note is open on the side without focus.")

        await workspace.handle(try XCTUnwrap(URL(string: "graphite://read?file=Target")))

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(reader.sourceIdentifier, "Target.md")
        XCTAssertEqual(workspace.markdownSession?.path.rawValue, "Target.md")
    }
}
