import XCTest
import CoreMedia
import GraphiteCore
@testable import GraphiteIndex
@testable import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// A camera and microphone that start without delivering anything: enough for a video
/// recording to begin, so the workspace's choice of destination can be seen.
private final class SilentCaptureSource: VideoCaptureSource, @unchecked Sendable {
    func start(camera: CameraPosition, deliveringOn deliveryQueue: DispatchQueue,
               samples: @escaping @Sendable (CMSampleBuffer, CaptureMediaKind) -> Void,
               events: @escaping @Sendable (VideoCaptureEvent) -> Void) async throws {}
    func availableCameras() async -> [CameraPosition] { [.back] }
    func switchCamera(to camera: CameraPosition) async throws {}
    func resumeAfterInterruption() async throws {}
    func stop() async {}
}

/// Where a lecture recording goes and what is inserted into the note it was started from: the
/// note's attachment folder (the current folder when no note is open), under a name made of the
/// note and the start time, and an embed in that note when it is still open.
@MainActor
final class WorkspaceRecordingDestinationTests: XCTestCase {

    private func makeFolder(_ prefix: String) throws -> URL {
        let folder = try TemporaryVault.make(prefix: prefix, for: self).root
        return folder.resolvingSymlinksInPath()
    }

    private func makeVault(attachmentFolderPath: String?) throws -> URL {
        let vault = try makeFolder("RecordingDestinationVault")
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Course"), withIntermediateDirectories: true)
        try Data("# Lecture\n\nNotes.\n".utf8).write(to: vault.appendingPathComponent("Course/Lecture.md"))
        if let attachmentFolderPath {
            try FileManager.default.createDirectory(at: vault.appendingPathComponent(".obsidian"), withIntermediateDirectories: true)
            try Data(#"{"attachmentFolderPath": "\#(attachmentFolderPath)"}"#.utf8).write(to: vault.appendingPathComponent(".obsidian/app.json"))
        }
        return vault
    }

    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    private struct Fixture {
        let workspace: WorkspaceModel
        let vault: URL
        let recoveryFolder: URL
    }

    private func makeFixture(attachmentFolderPath: String?, opensTheNote: Bool = true) async throws -> Fixture {
        let vault = try makeVault(attachmentFolderPath: attachmentFolderPath)
        let index = try VaultIndex(databaseURL: try makeFolder("RecordingDestinationIndex").appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        let store = VaultStore(root: vault)
        workspace.store = store
        workspace.index = index
        workspace.vaultSettings = try await store.settings()
        workspace.indexScan.hasFinished = true
        let recoveryFolder = try makeFolder("RecordingDestinationRecovery")
        workspace.recording.recoveryFolderLocation = { recoveryFolder }
        workspace.recording.makeVideoCaptureSource = { SilentCaptureSource() }
        if opensTheNote { _ = await workspace.open(try VaultPath("Course/Lecture.md")) }
        return Fixture(workspace: workspace, vault: vault, recoveryFolder: recoveryFolder)
    }

    private func relativePath(of location: URL?, in vault: URL) throws -> String {
        let path = try XCTUnwrap(location?.resolvingSymlinksInPath().path)
        return String(path.dropFirst(vault.path.count + 1))
    }

    private func assertNamedAfterTheNoteAndTheStartTime(_ path: String, directory: String, file: StaticString = #filePath, line: UInt = #line) {
        let pattern = "^" + NSRegularExpression.escapedPattern(for: directory) + #"Lecture Recording \d{4}-\d{2}-\d{2} \d{2}-\d{2}\.mp4$"#
        XCTAssertNotNil(path.range(of: pattern, options: .regularExpression), path, file: file, line: line)
    }

    private func storedManifest(in recoveryFolder: URL) throws -> [String: Any] {
        let manifests = try FileManager.default.contentsOfDirectory(at: recoveryFolder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        XCTAssertEqual(manifests.count, 1)
        let data = try Data(contentsOf: try XCTUnwrap(manifests.first))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testARecordingFromANoteGoesToTheFolderTheVaultSettingNamesForAttachments() async throws {
        let fixture = try await makeFixture(attachmentFolderPath: "Recordings")

        await fixture.workspace.startRecording(.video)

        XCTAssertEqual(fixture.workspace.recording.state, .recording)
        assertNamedAfterTheNoteAndTheStartTime(try relativePath(of: fixture.workspace.recording.destination, in: fixture.vault), directory: "Recordings/")
        XCTAssertEqual(fixture.workspace.recordingOrigin.note, try VaultPath("Course/Lecture.md"))
    }

    func testARecordingFromANoteWithASubfolderSettingGoesBesideTheNote() async throws {
        let fixture = try await makeFixture(attachmentFolderPath: "./attachments")

        await fixture.workspace.startRecording(.video)

        assertNamedAfterTheNoteAndTheStartTime(try relativePath(of: fixture.workspace.recording.destination, in: fixture.vault), directory: "Course/attachments/")
    }

    func testARecordingFromANoteInAVaultWithoutAnAttachmentSettingGoesToTheVaultFolder() async throws {
        let fixture = try await makeFixture(attachmentFolderPath: nil)

        await fixture.workspace.startRecording(.video)

        assertNamedAfterTheNoteAndTheStartTime(try relativePath(of: fixture.workspace.recording.destination, in: fixture.vault), directory: "")
    }

    func testARecordingWithNoNoteOpenGoesToTheCurrentFolderAndRemembersNoNote() async throws {
        let fixture = try await makeFixture(attachmentFolderPath: "Recordings", opensTheNote: false)

        await fixture.workspace.startRecording(.video)

        XCTAssertEqual(fixture.workspace.recording.state, .recording)
        let path = try relativePath(of: fixture.workspace.recording.destination, in: fixture.vault)
        XCTAssertNotNil(path.range(of: #"^[^/]+ Recording \d{4}-\d{2}-\d{2} \d{2}-\d{2}\.mp4$"#, options: .regularExpression), path)
        XCTAssertNil(fixture.workspace.recordingOrigin.note)
    }

    func testARecordingFollowsItsNoteWhenTheNoteIsRenamed() async throws {
        let fixture = try await makeFixture(attachmentFolderPath: "Recordings")
        await fixture.workspace.startRecording(.video)
        _ = await fixture.workspace.move(try VaultPath("Course/Lecture.md"), to: try VaultPath("Course/Lecture 5.md"))
        XCTAssertEqual(fixture.workspace.recordingOrigin.note, try VaultPath("Course/Lecture 5.md"))
        _ = await fixture.workspace.move(try VaultPath("Course"), to: try VaultPath("Archive"))
        XCTAssertEqual(fixture.workspace.recordingOrigin.note, try VaultPath("Archive/Lecture 5.md"), "A folder renamed around it too.")
    }

    func testTheRecoveryManifestNamesTheDestinationAndTheNoteTheRecordingStartedFrom() async throws {
        let fixture = try await makeFixture(attachmentFolderPath: "./attachments")

        await fixture.workspace.startRecording(.video)

        let manifest = try storedManifest(in: fixture.recoveryFolder)
        // The stretches of the clock are added a moment later, away from the main actor.
        XCTAssertEqual(Set(manifest.keys).subtracting(["stretches"]), ["destinationPath", "notePath", "startedAt"],
                       "The vault identifier is left out when the vault has none.")
        XCTAssertEqual(manifest["notePath"] as? String, "Course/Lecture.md")
        let destinationPath = try XCTUnwrap(manifest["destinationPath"] as? String)
        assertNamedAfterTheNoteAndTheStartTime(destinationPath, directory: "Course/attachments/")
        XCTAssertEqual(destinationPath, try relativePath(of: fixture.workspace.recording.destination, in: fixture.vault))
    }

    func testAFinishedRecordingIsEmbeddedInTheNoteItWasStartedFromWhileThatNoteIsOpen() async throws {
        let fixture = try await makeFixture(attachmentFolderPath: "Recordings")
        await fixture.workspace.startRecording(.video)
        let destination = try XCTUnwrap(fixture.workspace.recording.destination)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("video".utf8).write(to: destination)
        let session = try XCTUnwrap(fixture.workspace.markdownSession)

        await fixture.workspace.recordingDidFinish(at: destination)

        XCTAssertTrue(session.text.contains("![[\(destination.lastPathComponent)]]"), session.text)
        XCTAssertNil(fixture.workspace.recordingOrigin.note)
        XCTAssertNil(fixture.workspace.errorMessage)
    }

    /// The recording kept the note's old name, found no such note open and was left out of it without a word.
    func testAFinishedRecordingIsEmbeddedInItsNoteRenamedWhileItRan() async throws {
        let fixture = try await makeFixture(attachmentFolderPath: "Recordings")
        await fixture.workspace.startRecording(.video)
        let destination = try XCTUnwrap(fixture.workspace.recording.destination)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("video".utf8).write(to: destination)
        let session = try XCTUnwrap(fixture.workspace.markdownSession)
        let newPath = try VaultPath("Course/Fourier series.md")
        _ = await fixture.workspace.move(try VaultPath("Course/Lecture.md"), to: newPath)
        XCTAssertEqual(session.path, newPath)

        await fixture.workspace.recordingDidFinish(at: destination)

        XCTAssertTrue(session.text.contains("![[\(destination.lastPathComponent)]]"), session.text)
        XCTAssertNil(fixture.workspace.errorMessage)
    }

    /// A workspace whose vault has a recording that could not be saved, and the folder the vault is in. The recording
    /// holds no audio, so saving it again fails too, after its destination was decided.
    private func workspaceWithAFailedRecording() async throws -> (workspace: WorkspaceModel, vault: URL, recovery: URL) {
        let vault = try makeFolder("RecordingMovedVault").appendingPathComponent("Semester", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        workspace.recording.makeVideoCaptureSource = { SilentCaptureSource() }
        await workspace.startRecording(.video)
        let destination = try XCTUnwrap(workspace.recording.destination)
        let recovery = try makeFolder("RecordingMovedRecovery").appendingPathComponent("Lecture.m4a")
        try Data("no audio".utf8).write(to: recovery)
        workspace.recording.adoptRecording(at: recovery, destination: destination, state: .failed, message: "Saving failed.")
        return (workspace, vault, recovery)
    }

    /// Saving again went on trying the vault's old folder until the next launch.
    func testARecordingWaitingToBeSavedFollowsItsVaultsMovedFolder() async throws {
        let (workspace, vault, recovery) = try await workspaceWithAFailedRecording()
        let movedVault = vault.deletingLastPathComponent().appendingPathComponent("Autumn semester", isDirectory: true)
        try FileManager.default.moveItem(at: vault, to: movedVault)
        await workspace.vaultFolderDidMove(to: movedVault)
        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, "Autumn semester")

        await workspace.retryRecordingPublication()

        XCTAssertEqual(workspace.recording.destination?.deletingLastPathComponent().resolvingSymlinksInPath().path, movedVault.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: recovery.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.path), "Nothing is made at the old place.")
    }

    func testARecordingOfAMovedVaultThatIsNotOpenIsKeptAndSaysWhichVaultToOpen() async throws {
        let (workspace, vault, recovery) = try await workspaceWithAFailedRecording()
        try await workspace.openFolderAsVault(try makeFolder("RecordingOtherVault"))
        try FileManager.default.moveItem(at: vault, to: vault.deletingLastPathComponent().appendingPathComponent("Autumn semester", isDirectory: true))

        await workspace.retryRecordingPublication()

        XCTAssertEqual(workspace.recording.state, .failed)
        XCTAssertEqual(workspace.recording.recoveryURL, recovery)
        XCTAssertTrue(FileManager.default.fileExists(atPath: recovery.path))
        XCTAssertEqual(workspace.errorMessage?.contains("“Semester”"), true, workspace.errorMessage ?? "Nothing was said.")
    }

    func testAFinishedRecordingIsNotEmbeddedWhenItsNoteHasBeenClosed() async throws {
        let fixture = try await makeFixture(attachmentFolderPath: "Recordings")
        let openedTab = await fixture.workspace.open(try VaultPath("Course/Lecture.md"))
        let tabID = try XCTUnwrap(openedTab)
        await fixture.workspace.startRecording(.video)
        let destination = try XCTUnwrap(fixture.workspace.recording.destination)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("video".utf8).write(to: destination)
        await fixture.workspace.closeTab(tabID)
        XCTAssertNil(fixture.workspace.openMarkdownSession(at: try VaultPath("Course/Lecture.md")))

        await fixture.workspace.recordingDidFinish(at: destination)

        XCTAssertEqual(try String(contentsOf: fixture.vault.appendingPathComponent("Course/Lecture.md"), encoding: .utf8), "# Lecture\n\nNotes.\n")
        XCTAssertNil(fixture.workspace.errorMessage, "The recording is saved; only the embed is skipped.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
    }
}
