/**
 * File: CloudDownloadsInMovesTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: A rename reads every note whose links it may change, and reading a note still in the cloud downloads
 *              it. Against a file provider whose downloads take as long as the test says, the notes a move reads are
 *              downloaded side by side, not one after another, also when Graphite cannot tell them from local notes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

import XCTest
@testable import GraphiteCore
@testable import GraphiteIndex
#if canImport(GraphiteTestSupport) // The hosted iPad tests compile its files into their own bundle.
import GraphiteTestSupport
#endif
import Synchronization

/// A file provider keeping notes in the cloud. Reading such a note downloads it and waits for the
/// download, `downloadSeconds` long; a download asked for runs without anyone waiting for it. At most
/// `downloadsAtOnce` downloads run side by side and the others wait their turn, as iCloud's do.
///
/// `marksPlaceholders` says whether the file system marks a note in the cloud as a placeholder, as
/// iCloud Drive on the Mac does (`SF_DATALESS`), so that Graphite can ask for it before reading it.
/// Without the mark Graphite cannot tell such a note from one on the device, and only its read
/// downloads it.
final class SlowCloudFileProvider: Sendable {
    private struct State {
        var notesInTheCloud: Set<String> = []
        var downloadsUnderWay: [String: DispatchGroup] = [:]
        /// Downloads asked for while `downloadsAtOnce` ran, in the order asked.
        var downloadsWaitingTheirTurn: [String] = []
        var downloadsRunning = 0
        var mostDownloadsAtOnce = 0
        var downloadsStartedByReads = 0
    }

    let downloadSeconds: Double
    let downloadsAtOnce: Int
    let marksPlaceholders: Bool
    private let state = Mutex(State())

    init(downloadSeconds: Double, downloadsAtOnce: Int = 16, marksPlaceholders: Bool) {
        self.downloadSeconds = downloadSeconds
        self.downloadsAtOnce = downloadsAtOnce
        self.marksPlaceholders = marksPlaceholders
    }

    /// The most downloads that ran at the same time.
    var mostDownloadsAtOnce: Int { state.withLock { state in state.mostDownloadsAtOnce } }
    /// Downloads no request had started before a read needed the note.
    var downloadsStartedByReads: Int { state.withLock { state in state.downloadsStartedByReads } }

    /// The note at `location` leaves the device: its bytes stay at the path, read only through the provider.
    func evict(_ location: URL) {
        state.withLock { state in _ = state.notesInTheCloud.insert(Self.key(of: location)) }
    }

    /// What `VaultFileOperations` asks of this provider.
    var cloudFileStatus: CloudFileStatus {
        CloudFileStatus(isNotDownloaded: { [self] location in isInTheCloud(location) },
                        isDatalessPlaceholder: { [self] location in marksPlaceholders && isInTheCloud(location) },
                        requestDownload: { [self] location in if marksPlaceholders { _ = startDownload(of: location, byRead: false) } })
    }

    /// A store whose coordinated reads download a note in the cloud first, as a file provider's do.
    func store(at root: URL) -> VaultStore {
        VaultStore(root: root) { [self] location in
            startDownload(of: location, byRead: true)?.wait()
            return try Data(contentsOf: location)
        }
    }

    private func isInTheCloud(_ location: URL) -> Bool {
        state.withLock { state in state.notesInTheCloud.contains(Self.key(of: location)) }
    }

    /// The download of the note at `location`, started now unless it already runs; nil when the note is on the device.
    private func startDownload(of location: URL, byRead: Bool) -> DispatchGroup? {
        let key = Self.key(of: location)
        let (download, startsNow): (DispatchGroup?, Bool) = state.withLock { state in
            guard state.notesInTheCloud.contains(key) else { return (nil, false) }
            if let running = state.downloadsUnderWay[key] { return (running, false) }
            let download = DispatchGroup()
            download.enter()
            state.downloadsUnderWay[key] = download
            if byRead { state.downloadsStartedByReads += 1 }
            guard state.downloadsRunning < downloadsAtOnce else {
                state.downloadsWaitingTheirTurn.append(key)
                return (download, false)
            }
            Self.countStart(in: &state)
            return (download, true)
        }
        if startsNow { finishLater(key) }
        return download
    }

    private static func countStart(in state: inout State) {
        state.downloadsRunning += 1
        state.mostDownloadsAtOnce = max(state.mostDownloadsAtOnce, state.downloadsRunning)
    }

    /// Ends the download of `key` once it has taken `downloadSeconds`, then starts the next waiting one.
    private func finishLater(_ key: String) {
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + downloadSeconds) { [self] in
            let (finished, next): (DispatchGroup?, String?) = state.withLock { state in
                state.downloadsRunning -= 1
                state.notesInTheCloud.remove(key)
                let finished = state.downloadsUnderWay.removeValue(forKey: key)
                guard !state.downloadsWaitingTheirTurn.isEmpty else { return (finished, nil) }
                Self.countStart(in: &state)
                return (finished, state.downloadsWaitingTheirTurn.removeFirst())
            }
            finished?.leave()
            if let next { finishLater(next) }
        }
    }

    private static func key(of location: URL) -> String { location.resolvingSymlinksInPath().standardizedFileURL.path }
}

final class CloudDownloadsInMovesTests: XCTestCase {
    /// A vault of `files`, indexed while every note was on the device.
    private func makeIndexedVault(_ files: [String: String]) async throws -> (root: URL, index: VaultIndex) {
        let root = try TemporaryVault.make(prefix: "CloudDownloads", for: self).root.resolvingSymlinksInPath()
        for (path, text) in files {
            let location = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: location)
        }
        let indexFolder = try TemporaryVault.make(prefix: "CloudDownloadsIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: root)
        return (root, index)
    }

    /// Plans and makes the move, as `WorkspaceModel.move` does, and says how long that took.
    private func timedMove(_ path: String, to destination: String, through operations: VaultFileOperations) async throws -> (MoveReport, Duration) {
        let clock = ContinuousClock()
        let start = clock.now
        let plan = try await operations.linkUpdates(forMoving: try VaultPath(path), to: try VaultPath(destination))
        let report = try await operations.move(try VaultPath(path), to: try VaultPath(destination), applying: plan)
        return (report, clock.now - start)
    }

    private static func secondsText(_ duration: Duration) -> String {
        String(format: "%.2f s", Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18)
    }

    /// The freeze reported 2026-12-14 on the devices: in iCloud Drive a rename read its linking notes
    /// one after another, each read waiting for its note's download. A file provider whose placeholders
    /// Graphite cannot tell, so that nothing asks for them first: the reads still overlap.
    func testNotesInTheCloudThatGraphiteCannotTellAreDownloadedSideBySide() async throws {
        let linkerCount = 48
        var files = ["Target.md": "# Target\n"]
        for number in 0..<linkerCount { files["Linker \(number).md"] = "See [[Target]].\n" }
        let (root, index) = try await makeIndexedVault(files)
        let provider = SlowCloudFileProvider(downloadSeconds: 0.1, marksPlaceholders: false)
        for number in 0..<linkerCount { provider.evict(root.appendingPathComponent("Linker \(number).md")) }
        let operations = VaultFileOperations(store: provider.store(at: root), index: index, cloudFileStatus: provider.cloudFileStatus)

        let (report, elapsed) = try await timedMove("Target.md", to: "Renamed.md", through: operations)

        XCTAssertEqual(report.updatedNotes.count, linkerCount)
        XCTAssertTrue(report.failures.isEmpty, "\(report.failures)")
        for number in 0..<linkerCount {
            XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Linker \(number).md"), encoding: .utf8), "See [[Renamed]].\n")
        }
        XCTAssertEqual(provider.downloadsStartedByReads, linkerCount, "Graphite could not ask for them, so each read downloaded its note.")
        XCTAssertGreaterThanOrEqual(provider.mostDownloadsAtOnce, AtomicFileWriter.filesReadAtOnce / 2, "One read at a time downloaded one note at a time.")
        XCTAssertLessThan(elapsed, .seconds(Double(linkerCount) * provider.downloadSeconds / 2), "One after another: 4.8 s.")
    }

    /// A folder's notes are read too, as their own relative links change from the new folder. With them
    /// and the notes linking in all in the cloud, those Graphite can tell are asked for before the first read.
    func testAFolderInTheCloudIsDownloadedSideBySideAndAskedForFirst() async throws {
        var files = ["Index.md": "[[Course/Lecture 0]]\n"]
        for number in 0..<32 { files["Course/Lecture \(number).md"] = "Back to [[Index]], next [[Lecture \(number + 1)]].\n" }
        let (root, index) = try await makeIndexedVault(files)
        let provider = SlowCloudFileProvider(downloadSeconds: 0.1, marksPlaceholders: true)
        for path in files.keys { provider.evict(root.appendingPathComponent(path)) }
        let operations = VaultFileOperations(store: provider.store(at: root), index: index, cloudFileStatus: provider.cloudFileStatus)

        let (report, elapsed) = try await timedMove("Course", to: "Lectures", through: operations)

        XCTAssertTrue(report.failures.isEmpty, "\(report.failures)")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Index.md"), encoding: .utf8), "[[Lectures/Lecture 0]]\n")
        XCTAssertEqual(provider.downloadsStartedByReads, 0, "Every note read was asked for first.")
        XCTAssertGreaterThanOrEqual(provider.mostDownloadsAtOnce, 8)
        XCTAssertLessThan(elapsed, .seconds(33 * provider.downloadSeconds / 2), "One after another: 3.3 s.")
    }

    /// Renames a folder and a much-linked note in a vault whose notes are in the cloud, for a provider whose
    /// placeholders Graphite can tell and for one whose it cannot, and prints how long each took. With
    /// GRAPHITE_CLOUD_DOWNLOAD_SECONDS=0.87, a download takes as long as in iCloud Drive on the Mac (2026-12-14).
    func testRenamesInAVaultInTheCloudRewriteEveryLinkingNote() async throws {
        let downloadSeconds = ProcessInfo.processInfo.environment["GRAPHITE_CLOUD_DOWNLOAD_SECONDS"].flatMap { seconds in Double(seconds) } ?? 0.02
        // A simulator without an Apple Account has no iCloud Drive to keep a vault in, so the provider stands for it.
        print("Cloud renames: iCloud account signed in:", FileManager.default.ubiquityIdentityToken != nil)
        for marksPlaceholders in [false, true] {
            var files = ["Much linked.md": "# Much linked\n"]
            for number in 0..<107 { files["Course/Lecture \(number).md"] = "Next: [[Lecture \((number * 37) % 107)]]\n" }
            for number in 0..<200 { files["Linkers/Linker \(number).md"] = "See [[Much linked]].\n" }
            let (root, index) = try await makeIndexedVault(files)
            let provider = SlowCloudFileProvider(downloadSeconds: downloadSeconds, marksPlaceholders: marksPlaceholders)
            for path in files.keys where path != "Much linked.md" { provider.evict(root.appendingPathComponent(path)) }
            let operations = VaultFileOperations(store: provider.store(at: root), index: index, cloudFileStatus: provider.cloudFileStatus)

            let (folderReport, folderElapsed) = try await timedMove("Course", to: "Lectures", through: operations)
            let (noteReport, noteElapsed) = try await timedMove("Much linked.md", to: "Renamed.md", through: operations)

            let providerKind = marksPlaceholders ? "placeholders marked" : "placeholders not marked"
            print("Cloud renames (\(providerKind), \(downloadSeconds) s a download, \(AtomicFileWriter.filesReadAtOnce) read at once):",
                  "folder of 107 notes \(Self.secondsText(folderElapsed)),",
                  "\(folderReport.updatedNotes.count) rewritten;",
                  "note 200 notes link to \(Self.secondsText(noteElapsed)),",
                  "\(noteReport.updatedNotes.count) rewritten, \(provider.mostDownloadsAtOnce) downloads at once")
            XCTAssertTrue(folderReport.failures.isEmpty, "\(folderReport.failures)")
            XCTAssertTrue(noteReport.failures.isEmpty, "\(noteReport.failures)")
            XCTAssertEqual(noteReport.updatedNotes.count, 200)
            XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Linkers/Linker 7.md"), encoding: .utf8), "See [[Renamed]].\n")
        }
    }
}
