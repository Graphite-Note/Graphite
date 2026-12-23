/**
 * File: AddOnPackStoreTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Downloading add-on packs: a pack is used only when every file arrived whole, a stopped download goes on
 *              from the files that arrived, and a new revision fetches only what it changed.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import XCTest
import CryptoKit
import os
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteApple

/// Add-on packs downloaded from a folder of files (a file:// address stands in for the
/// server): a pack is used only when every file arrived whole, and nothing changes on the
/// device when one does not.
final class AddOnPackStoreTests: XCTestCase {
    private var server: URL!
    private var store: AddOnPackStore!
    private let session = URLSession(configuration: .ephemeral)

    override func setUpWithError() throws {
        let root = try TemporaryVault.make(prefix: "AddOnPackStoreTests", for: self).root
        server = root.appendingPathComponent("Server", isDirectory: true)
        try FileManager.default.createDirectory(at: server, withIntermediateDirectories: true)
        store = AddOnPackStore(packsFolder: root.appendingPathComponent("Add-ons", isDirectory: true))
    }

    /// Puts `contents` on the server under `name` and returns the file as a pack lists it.
    private func serve(_ name: String, _ contents: String) throws -> AddOnFile {
        let data = Data(contents.utf8)
        let location = server.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: location)
        let hash = SHA256.hash(data: data).map { byte in String(format: "%02x", byte) }.joined()
        return AddOnFile(name: name, byteCount: Int64(data.count), sha256: hash)
    }

    private func pack(revision: String = "first", files: [AddOnFile]) -> AddOnPack {
        AddOnPack(id: "pictures", title: "Pictures", revision: revision, baseAddress: server, files: files)
    }

    func testAPackIsInstalledOnlyOnceEveryFileArrivedAndMatched() async throws {
        let pictures = pack(files: [try serve("one.jpg", "first picture"), try serve("two.jpg", "second picture")])
        XCTAssertFalse(store.isInstalled(pictures))
        XCTAssertNil(store.location(of: pictures.files[0], in: pictures))

        try await store.install(pictures, using: session)

        XCTAssertTrue(store.isInstalled(pictures))
        let location = try XCTUnwrap(store.location(of: pictures.files[1], in: pictures))
        XCTAssertEqual(try String(contentsOf: location, encoding: .utf8), "second picture")
        XCTAssertEqual(pictures.byteCount, Int64("first picture".utf8.count + "second picture".utf8.count))
    }

    /// The Graphite Guide is a pack of a whole vault: its files are named by their paths, with spaces and accents.
    func testAPackOfAFolderKeepsItsFilesInTheirFolders() async throws {
        let guide = pack(files: [try serve("Start here.md", "# Welcome"), try serve("1 New to files/What a vault is.md", "A folder."),
                                 try serve(".obsidian/app.json", "{}"), try serve("6 Everyday examples/Restaurants/Green Door Café.md", "Soup.")])

        try await store.install(guide, using: session)

        XCTAssertTrue(store.isInstalled(guide))
        let folder = store.folder(of: guide)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("1 New to files/What a vault is.md"), encoding: .utf8), "A folder.")
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("6 Everyday examples/Restaurants/Green Door Café.md"), encoding: .utf8), "Soup.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(".obsidian/app.json").path))
    }

    func testAFileThatDoesNotMatchItsHashLeavesNothingInstalled() async throws {
        let good = try serve("one.jpg", "first picture")
        var damaged = try serve("two.jpg", "second picture")
        damaged = AddOnFile(name: damaged.name, byteCount: damaged.byteCount, sha256: String(repeating: "0", count: 64))
        let pictures = pack(files: [good, damaged])

        do {
            try await store.install(pictures, using: session)
            XCTFail("A damaged file must stop the install.")
        } catch let error as AddOnPackStore.InstallError {
            XCTAssertEqual(error, .fileDoesNotMatch(fileName: "two.jpg"))
        }

        XCTAssertFalse(store.isInstalled(pictures))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folder(of: pictures).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.stagingFolder(of: pictures).appendingPathComponent("two.jpg").path),
                       "A damaged file is never kept.")
    }

    /// A download cut off keeps the files that arrived whole, and the next try fetches only the rest.
    func testADownloadThatStoppedGoesOnFromTheFilesThatArrived() async throws {
        let good = try serve("one.jpg", "first picture")
        let second = try serve("two.jpg", "second picture")
        let damaged = AddOnFile(name: second.name, byteCount: second.byteCount, sha256: String(repeating: "0", count: 64))
        // The two are fetched side by side: a damaged file that arrives first stops the other, so it is tried until the
        // good one is in.
        let counts = ProgressCounts()
        for _ in 0..<100 where counts.values.last?.filesReady != 1 {
            do {
                try await store.install(pack(files: [good, damaged]), using: session) { filesReady, fileCount in counts.append(filesReady, fileCount) }
                XCTFail("A damaged file must stop the install.")
            } catch is AddOnPackStore.InstallError {}
        }
        XCTAssertEqual(counts.values.last?.filesReady, 1, "The good file never arrived.")
        try FileManager.default.removeItem(at: server.appendingPathComponent("one.jpg"))

        try await store.install(pack(files: [good, second]), using: session)

        let location = try XCTUnwrap(store.location(of: good, in: pack(files: [good, second])))
        XCTAssertEqual(try String(contentsOf: location, encoding: .utf8), "first picture", "Taken from what the first try left.")
    }

    /// A new revision fetches only the files it changed: the others are taken from the revision on the device.
    func testANewRevisionTakesItsUnchangedFilesFromTheDevice() async throws {
        let unchanged = try serve("Notes/one.md", "the same note")
        let first = pack(revision: "first", files: [unchanged, try serve("two.md", "old note")])
        try await store.install(first, using: session)
        let second = pack(revision: "second", files: [unchanged, try serve("two.md", "new note")])
        try FileManager.default.removeItem(at: server.appendingPathComponent("Notes/one.md"))
        let counts = ProgressCounts()

        try await store.install(second, using: session) { filesReady, fileCount in counts.append(filesReady, fileCount) }

        XCTAssertTrue(store.isInstalled(second))
        XCTAssertEqual(try String(contentsOf: try XCTUnwrap(store.location(of: unchanged, in: second)), encoding: .utf8), "the same note")
        XCTAssertEqual(try String(contentsOf: try XCTUnwrap(store.location(of: second.files[1], in: second)), encoding: .utf8), "new note")
        XCTAssertEqual(counts.values.first?.filesReady, 1, "The unchanged file counts as in before anything is fetched.")
        XCTAssertEqual(counts.values.last, ProgressCounts.Value(filesReady: 2, fileCount: 2))
    }

    func testProgressCountsEveryFileOnceAndOnlyForward() async throws {
        let files = try (1...20).map { number in try serve("Pictures/\(number).jpg", "picture \(number)") }
        let counts = ProgressCounts()

        try await store.install(pack(files: files), using: session) { filesReady, fileCount in counts.append(filesReady, fileCount) }

        XCTAssertEqual(counts.values.map(\.filesReady), Array(0...20))
        XCTAssertEqual(Set(counts.values.map(\.fileCount)), [20])
    }

    /// A stray file in the staging folder (from another revision) is not moved into place with the pack.
    func testAFileThatIsNotThePacksIsLeftOut() async throws {
        let pictures = pack(files: [try serve("one.jpg", "first picture")])
        let stray = store.stagingFolder(of: pictures).appendingPathComponent("Old/stray.jpg")
        try FileManager.default.createDirectory(at: stray.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: stray)

        try await store.install(pictures, using: session)

        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folder(of: pictures).appendingPathComponent("Old/stray.jpg").path))
    }

    func testOnlyErrorsThatCanGoAwayAreAskedAgain() {
        XCTAssertTrue(AddOnPackStore.isWorthAskingAgain(URLError(.timedOut)))
        XCTAssertTrue(AddOnPackStore.isWorthAskingAgain(URLError(.networkConnectionLost)))
        XCTAssertTrue(AddOnPackStore.isWorthAskingAgain(AddOnPackStore.InstallError.unexpectedResponse(fileName: "a", statusCode: 503)))
        XCTAssertFalse(AddOnPackStore.isWorthAskingAgain(URLError(.notConnectedToInternet)))
        XCTAssertFalse(AddOnPackStore.isWorthAskingAgain(URLError(.cancelled)))
        XCTAssertFalse(AddOnPackStore.isWorthAskingAgain(URLError(.cannotWriteToFile)), "A full disk stays full.")
        XCTAssertFalse(AddOnPackStore.isWorthAskingAgain(AddOnPackStore.InstallError.unexpectedResponse(fileName: "a", statusCode: 404)))
        XCTAssertFalse(AddOnPackStore.isWorthAskingAgain(AddOnPackStore.InstallError.fileDoesNotMatch(fileName: "a")))
    }

    func testANewRevisionIsDownloadedAgainAndReplacesTheOldFiles() async throws {
        let first = pack(revision: "first", files: [try serve("one.jpg", "old picture")])
        try await store.install(first, using: session)
        let second = pack(revision: "second", files: [try serve("one.jpg", "new picture")])
        XCTAssertFalse(store.isInstalled(second), "Another revision is not the one installed.")

        try await store.install(second, using: session)

        XCTAssertTrue(store.isInstalled(second))
        XCTAssertFalse(store.isInstalled(first))
        let location = try XCTUnwrap(store.location(of: second.files[0], in: second))
        XCTAssertEqual(try String(contentsOf: location, encoding: .utf8), "new picture")
    }

    func testRemovingAPackDeletesItsFiles() async throws {
        let pictures = pack(files: [try serve("one.jpg", "first picture")])
        try await store.install(pictures, using: session)

        try store.remove(pictures)

        XCTAssertFalse(store.isInstalled(pictures))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folder(of: pictures).path))
    }

    func testThePackFolderIsBelowApplicationSupportNeverAVault() throws {
        let applicationSupport = URL(fileURLWithPath: "/tmp/Application Support", isDirectory: true)
        let store = try AddOnPackStore.inApplicationSupport(applicationSupport)
        XCTAssertEqual(store.packsFolder.path, "/tmp/Application Support/Graphite/Add-ons")
    }
}

/// The counts an install reports, in the order it reports them.
private final class ProgressCounts: Sendable {
    struct Value: Equatable {
        let filesReady: Int
        let fileCount: Int
    }

    private let recorded = OSAllocatedUnfairLock(initialState: [Value]())

    var values: [Value] { recorded.withLock { values in values } }

    func append(_ filesReady: Int, _ fileCount: Int) {
        recorded.withLock { values in values.append(Value(filesReady: filesReady, fileCount: fileCount)) }
    }
}
