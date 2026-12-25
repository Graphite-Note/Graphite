import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

/// A settings file Graphite cannot read is an error the person sees, never an empty result.
final class VaultStoreConfigurationReadingTests: XCTestCase {
    private var vault: URL!

    override func setUpWithError() throws {
        vault = try TemporaryVault.make(prefix: "Vault", for: self).root
        try FileManager.default.createDirectory(at: vault.appendingPathComponent(".obsidian"), withIntermediateDirectories: true)
    }

    /// One byte over the 1 MiB limit on settings files.
    private func writeOversizedConfiguration(named fileName: String) throws {
        let oversizedBytes = 1_048_576 + 1
        try Data(repeating: 0x20, count: oversizedBytes).write(to: vault.appendingPathComponent(".obsidian/\(fileName)"))
    }

    func testBookmarksThrowForAFileOverTheSizeLimitInsteadOfShowingNone() async throws {
        try writeOversizedConfiguration(named: "bookmarks.json")
        let store = VaultStore(root: vault)
        do {
            _ = try await store.bookmarks()
            XCTFail("An unreadable bookmarks file must not read as an empty list.")
        } catch let error as GraphiteError {
            guard case .oversized = error else { return XCTFail("Expected the oversized error, got \(error).") }
        }
    }

    func testCommunityPluginListThrowsForAFileOverTheSizeLimit() async throws {
        try writeOversizedConfiguration(named: "community-plugins.json")
        let store = VaultStore(root: vault)
        do {
            _ = try await store.communityPluginList()
            XCTFail("An unreadable plugin list must not read as no plugins.")
        } catch let error as GraphiteError {
            guard case .oversized = error else { return XCTFail("Expected the oversized error, got \(error).") }
        }
    }

    func testTemplateAndDailyNoteSettingsThrowForAFileOverTheSizeLimit() async throws {
        try writeOversizedConfiguration(named: "templates.json")
        try writeOversizedConfiguration(named: "daily-notes.json")
        let store = VaultStore(root: vault)
        do {
            _ = try await store.templateSettings()
            XCTFail("An unreadable templates file must not read as the defaults.")
        } catch let error as GraphiteError {
            guard case .oversized = error else { return XCTFail("Expected the oversized error, got \(error).") }
        }
        do {
            _ = try await store.dailyNoteSettings()
            XCTFail("An unreadable daily notes file must not read as the defaults.")
        } catch let error as GraphiteError {
            guard case .oversized = error else { return XCTFail("Expected the oversized error, got \(error).") }
        }
    }

    /// Half of a settings file, as a sync leaves it for a moment, says nothing of the folders the whole file names.
    func testTemplateDailyNoteAndCalendarSettingsThrowForAFileHalfWritten() async throws {
        let store = VaultStore(root: vault)
        for name in ["templates.json", "daily-notes.json", "graphite-calendar.json"] {
            try Data(#"{"folder": "Jour"#.utf8).write(to: vault.appendingPathComponent(".obsidian/" + name))
        }
        do {
            _ = try await store.templateSettings()
            XCTFail("Half a templates file must not read as the defaults.")
        } catch { XCTAssertEqual(error as? SettingsFileProblem, .notAJSONObject(path: ".obsidian/templates.json")) }
        do {
            _ = try await store.dailyNoteSettings()
            XCTFail("Half a daily notes file must not read as the defaults.")
        } catch { XCTAssertEqual(error as? SettingsFileProblem, .notAJSONObject(path: ".obsidian/daily-notes.json")) }
        do {
            _ = try await store.calendarSettings()
            XCTFail("Half a calendar file must not read as the defaults.")
        } catch { XCTAssertEqual(error as? SettingsFileProblem, .notAJSONObject(path: ".obsidian/graphite-calendar.json")) }
        try Data().write(to: vault.appendingPathComponent(".obsidian/daily-notes.json"))
        let settings = try await store.dailyNoteSettings()
        XCTAssertEqual(settings, DailyNoteSettings(), "A file without content reads as the defaults.")
    }

    func testUpdatingBookmarksFailsForAFileOverTheSizeLimitAndLeavesItAsItWas() async throws {
        try writeOversizedConfiguration(named: "bookmarks.json")
        let location = vault.appendingPathComponent(".obsidian/bookmarks.json")
        let before = try Data(contentsOf: location)
        let store = VaultStore(root: vault)
        do {
            try await store.updateBookmarks { bookmarks in bookmarks.add(.search("todo")) }
            XCTFail("The update must fail rather than start from an empty list.")
        } catch is GraphiteError {}
        XCTAssertEqual(try Data(contentsOf: location), before)
    }

    func testMissingSettingsFilesStillReadAsEmptyOrDefault() async throws {
        let store = VaultStore(root: vault)
        let bookmarks = try await store.bookmarks()
        XCTAssertEqual(bookmarks.items, [])
        let plugins = try await store.communityPluginList()
        XCTAssertEqual(plugins.enabledIdentifiers, [])
        let templates = try await store.templateSettings()
        XCTAssertEqual(templates, TemplateSettings())
    }

    private static func write(_ data: Data, to location: URL) {
        do { try data.write(to: location) } catch { XCTFail("The settings file could not be written: \(error)") }
    }

    /// Two windows on the vault follow a rename in the same settings file at the same moment.
    func testAChangeMadeWhileASettingsFileIsRewrittenIsKeptAndSoIsTheNewOne() async throws {
        let store = VaultStore(root: vault), otherWindow = VaultStore(root: vault)
        try await otherWindow.updateBookmarks { bookmarks in bookmarks.add(.search("first")) }
        let location = vault.appendingPathComponent(".obsidian/bookmarks.json")
        var changes = 0
        let bookmarks = try await store.updateBookmarks { bookmarks in
            changes += 1
            if changes == 1 {
                var changedElsewhere = bookmarks
                changedElsewhere.add(.search("second"))
                Self.write(changedElsewhere.configurationData(), to: location)
            }
            bookmarks.add(.search("third"))
        }
        XCTAssertEqual(changes, 2)
        XCTAssertEqual(bookmarks.items.map(\.query), ["first", "second", "third"])
        let kept = try BookmarkList(configurationData: Data(contentsOf: location))
        XCTAssertEqual(kept.items.map(\.query), ["first", "second", "third"])
    }

    func testASettingsFileThatNeverStaysTheSameIsNotWrittenOver() async throws {
        let store = VaultStore(root: vault)
        let location = vault.appendingPathComponent(".obsidian/bookmarks.json")
        var written = Data(#"{"items":[]}"#.utf8)
        try written.write(to: location)
        do {
            _ = try await store.updateBookmarks { bookmarks in
                written.append(0x20)
                Self.write(written, to: location)
                bookmarks.add(.search("lost"))
            }
            XCTFail("A change that could not be saved must be reported.")
        } catch GraphiteError.conflict {}
        XCTAssertEqual(try Data(contentsOf: location), written)
    }
}
