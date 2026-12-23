/**
 * File: VaultStoreSettingsReadingTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Reading the settings files beside the store's actor: one that iCloud still downloads holds up neither a
 *              note nor another settings file, and a save made during a reading is not undone by it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Synchronization
import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

/// `VaultStore.readSettingsFile` and the settings read through it.
final class VaultStoreSettingsReadingTests: XCTestCase {
    func testASettingsFileStillAwaitedHoldsUpNeitherANoteNorAnotherSettingsFile() async throws {
        let vault = try TemporaryVault.make(files: [
            "Note.md": "A note.",
            ".obsidian/bookmarks.json": #"{"items": [{"type": "file", "path": "Note.md"}]}"#,
            ".obsidian/templates.json": #"{"folder": "Models"}"#,
        ], for: self).root
        let slowDownload = SlowDownload(ofFileNamed: "bookmarks.json")
        let store = VaultStore(root: vault, readContents: slowDownload.contents)
        let bookmarkReading = Task { try await store.bookmarks() }
        await slowDownload.hasBegun()

        let note = try await store.read(try VaultPath("Note.md"))
        let templates = try await store.templateSettings()

        XCTAssertFalse(slowDownload.hasEnded, "Both were read while the bookmarks were still awaited.")
        XCTAssertEqual(String(decoding: note.data, as: UTF8.self), "A note.")
        XCTAssertEqual(templates.folder, "Models")
        slowDownload.end()
        let bookmarks = try await bookmarkReading.value
        XCTAssertEqual(bookmarks.items.count, 1)
    }

    func testAReadingASaveOvertookIsMadeAgain() async throws {
        let vault = try TemporaryVault.make(files: [".obsidian/templates.json": #"{"folder": "Before"}"#], for: self).root
        let store = VaultStore(root: vault)
        let readingCount = Mutex(0)

        let folder = try await store.readSettingsFile(at: ".obsidian/templates.json", as: { configurationData in
            let isFirstReading = readingCount.withLock { count in
                count += 1
                return count == 1
            }
            if isFirstReading {
                try Data(#"{"folder": "After"}"#.utf8).write(to: vault.appendingPathComponent(".obsidian/templates.json"))
                store.settingsFilesRecord.withLock { record in record.countSave() }
            }
            return TemplateSettings(configurationData: configurationData).folder
        })

        XCTAssertEqual(folder, "After")
        XCTAssertEqual(readingCount.withLock { count in count }, 2)
    }

    func testASaveStartsFromTheSettingsReadBesideTheActor() async throws {
        let vault = try TemporaryVault.make(files: [".obsidian/app.json": #"{"tabSize": 4, "strictLineBreaks": false}"#], for: self).root
        let store = VaultStore(root: vault)
        var settings = try await store.settings()
        // Obsidian changes another key meanwhile.
        try Data(#"{"tabSize": 4, "strictLineBreaks": true}"#.utf8).write(to: vault.appendingPathComponent(".obsidian/app.json"))

        settings.tabSize = 2
        try await store.saveSettings(settings)

        let saved = try await store.settings()
        XCTAssertEqual(saved.tabSize, 2)
        XCTAssertTrue(saved.usesStrictLineBreaks, "Only the changed key is written.")
    }
}

/// A file provider that takes long to download one file: its reading waits until the test ends it.
private final class SlowDownload: Sendable {
    private let slowFileName: String
    private let beginning: (stream: AsyncStream<Void>, continuation: AsyncStream<Void>.Continuation) = AsyncStream.makeStream(of: Void.self)
    private let ending = DispatchSemaphore(value: 0)
    private let ended = Mutex(false)

    init(ofFileNamed slowFileName: String) { self.slowFileName = slowFileName }

    var hasEnded: Bool { ended.withLock { hasEnded in hasEnded } }

    func hasBegun() async { for await _ in beginning.stream {} }

    func end() { ending.signal() }

    /// Gives up after ten seconds, so that a test whose reads wait for it fails instead of never ending.
    @Sendable func contents(of location: URL) throws -> Data {
        if location.lastPathComponent == slowFileName {
            beginning.continuation.finish()
            _ = ending.wait(timeout: .now() + 10)
            ended.withLock { hasEnded in hasEnded = true }
        }
        return try Data(contentsOf: location)
    }
}
