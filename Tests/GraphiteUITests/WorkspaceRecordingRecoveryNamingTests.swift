import XCTest
import AVFoundation
import GraphiteCore
@testable import GraphiteIndex
@testable import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// The name a recording gets when it is saved from the recovery folder and no one knows
/// where it was meant to go.
@MainActor
final class WorkspaceRecordingRecoveryNamingTests: XCTestCase {

    private func makeFolder(_ prefix: String) throws -> URL {
        let folder = try TemporaryVault.make(prefix: prefix, for: self).root
        return folder.resolvingSymlinksInPath()
    }

    private func makeWorkspace(_ vault: URL) async throws -> WorkspaceModel {
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        let store = VaultStore(root: vault)
        workspace.store = store
        workspace.vaultSettings = try await store.settings()
        workspace.index = try VaultIndex(databaseURL: try makeFolder("RecoveryNamingIndex").appendingPathComponent("index.sqlite"))
        return workspace
    }

    /// A second of silence in an audio file the recovery folder keeps while recording.
    private func makeUnfinishedAudio(in folder: URL) throws -> URL {
        let location = folder.appendingPathComponent("\(UUID().uuidString).caf")
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44_100, channels: 1, interleaved: true))
        let file = try AVAudioFile(forWriting: location, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
        buffer.frameLength = 44_100
        try file.write(from: buffer)
        return location
    }

    /// Half past midnight, and half past eleven in the evening, on March 6 where the test runs: in Greenwich one of them is
    /// another day, east as well as west of it.
    private let timesOfTheDay = [(0, 30), (23, 30)].map { hour, minute in
        Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 3, day: 6, hour: hour, minute: minute))!
    }

    func testARecordingWithNoKnownDestinationIsNamedAfterTheDayItWasBegun() async throws {
        let vault = try makeFolder("RecoveryNamingVault")
        let workspace = try await makeWorkspace(vault)
        let unfinished = RecoverableRecording(mediaLocation: try makeUnfinishedAudio(in: try makeFolder("RecoveryNamingFolder")), manifest: nil,
                                              startedAt: timesOfTheDay[0], byteCount: 100_000)

        await workspace.recover(unfinished)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.selection?.name, "Recovered recording 2026-03-06.m4a")
        let savedPath = try XCTUnwrap(workspace.selection)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try savedPath.url(in: vault).path))
    }

    func testASecondRecoveryOfTheSameDayIsNamedBesideTheFirst() async throws {
        let vault = try makeFolder("RecoveryNamingVault")
        let workspace = try await makeWorkspace(vault)
        let folder = try makeFolder("RecoveryNamingFolder")
        for beginning in timesOfTheDay {
            let unfinished = RecoverableRecording(mediaLocation: try makeUnfinishedAudio(in: folder), manifest: nil,
                                                  startedAt: beginning, byteCount: 100_000)
            await workspace.recover(unfinished)
        }

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.selection?.name, "Recovered recording 2026-03-06 1.m4a")
    }
}
