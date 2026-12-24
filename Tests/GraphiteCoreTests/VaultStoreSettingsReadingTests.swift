/**
 * File: VaultStoreSettingsReadingTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Reading the settings files beside the store's actor: one that iCloud still downloads holds up neither a
 *              note nor another settings file, and a save made during a reading is not undone by it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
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

    /// A base of a vault in iCloud Drive loaded without end: a CSS snippet was only in iCloud, and its download never came.
    func testNoFileStillAwaitedHoldsUpABase() async throws {
        let awaitedReadings: [(fileName: String, read: @Sendable (VaultStore) async throws -> Void)] = [
            ("cards.css", { store in _ = await store.snippetStyleSheet(named: "cards") }),
            ("theme.css", { store in _ = await store.themeStyleSheet(named: "Minimal") }),
            ("manifest.json", { store in _ = try await store.installedCommunityPlugins() }),
            ("community-plugins.json", { store in _ = try await store.communityPluginList() }),
            ("graphite-calendar.json", { store in _ = try await store.calendarSettings() }),
            ("graphite-folder-styles.json", { store in _ = try await store.folderStyles() }),
            ("Lecture.md", { store in _ = try await store.read(try VaultPath("Lecture.md")) }),
        ]
        for (fileName, read) in awaitedReadings {
            let vault = try TemporaryVault.make(files: [
                "Notes.base": "views: []", "Lecture.md": "A lecture.",
                ".obsidian/snippets/cards.css": "a {}", ".obsidian/themes/Minimal/theme.css": "a {}",
                ".obsidian/plugins/sample/manifest.json": #"{"id": "sample", "name": "Sample", "version": "1.0.0"}"#,
                ".obsidian/community-plugins.json": "[]", ".obsidian/graphite-calendar.json": "{}", ".obsidian/graphite-folder-styles.json": "{}",
            ], for: self).root
            let slowDownload = SlowDownload(ofFileNamed: fileName)
            let store = VaultStore(root: vault, readContents: slowDownload.contents)
            let awaitedReading = Task { try await read(store) }
            await slowDownload.hasBegun()

            let base = try await store.read(try VaultPath("Notes.base"))
            _ = try await store.save(Data("views: [ ]".utf8), at: try VaultPath("Notes.base"), expecting: .revision(base.revision))

            XCTAssertFalse(slowDownload.hasEnded, "The base was read and saved while \(fileName) was still awaited.")
            slowDownload.end()
            _ = await awaitedReading.result // What the files say is tested with their settings.
        }
    }

    /// Each file still awaited holds a thread, and the system gives a process about 90: a plugin that reads its notes asks for more.
    func testHundredsOfFilesStillAwaitedHoldUpNoFileOnTheDevice() async throws {
        let vault = try TemporaryVault.make(files: ["Note.md": "A note.", "In the cloud.md": "Another."], for: self).root
        let downloads = StalledDownloads(ofFileNamed: "In the cloud.md", expectedReadings: 200)
        let store = VaultStore(root: vault, isOnlyInTheCloud: downloads.isOnlyInTheCloud, readContents: downloads.contents)
        let awaitedPath = try VaultPath("In the cloud.md")
        let awaitedReadings = (0..<downloads.expectedReadings).map { _ in Task { try await store.read(awaitedPath) } }
        await downloads.allAreAskedFor()

        let note = try await store.read(try VaultPath("Note.md"))

        XCTAssertFalse(downloads.haveEnded, "The note was read while the others were still awaited.")
        XCTAssertEqual(String(decoding: note.data, as: UTF8.self), "A note.")
        downloads.end()
        for reading in awaitedReadings {
            let snapshot = try await reading.value
            XCTAssertEqual(String(decoding: snapshot.data, as: UTF8.self), "Another.", "Each is read once it has arrived.")
        }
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

/// A file provider that delivers one file, asked for many times at once, only when the test says so.
private final class StalledDownloads: Sendable {
    let expectedReadings: Int
    private let fileName: String
    private let askedCount = Mutex(0)
    private let asked: (stream: AsyncStream<Void>, continuation: AsyncStream<Void>.Continuation) = AsyncStream.makeStream(of: Void.self)
    private let ending = DispatchSemaphore(value: 0)
    private let ended = Mutex(false)

    init(ofFileNamed fileName: String, expectedReadings: Int) {
        self.fileName = fileName
        self.expectedReadings = expectedReadings
    }

    var haveEnded: Bool { ended.withLock { haveEnded in haveEnded } }

    func allAreAskedFor() async { for await _ in asked.stream {} }

    func end() { for _ in 0..<expectedReadings { ending.signal() } }

    @Sendable func isOnlyInTheCloud(_ location: URL) -> Bool {
        guard location.lastPathComponent == fileName else { return false }
        let count = askedCount.withLock { count in
            count += 1
            return count
        }
        if count == expectedReadings { asked.continuation.finish() }
        return true
    }

    /// Gives up after ten seconds, as `SlowDownload` does.
    @Sendable func contents(of location: URL) throws -> Data {
        if location.lastPathComponent == fileName {
            _ = ending.wait(timeout: .now() + 10)
            ended.withLock { haveEnded in haveEnded = true }
        }
        return try Data(contentsOf: location)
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
