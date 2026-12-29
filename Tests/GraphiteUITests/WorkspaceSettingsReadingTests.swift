/**
 * File: WorkspaceSettingsReadingTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: What a vault opening shows while one of its settings files is still in iCloud.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 29/12/2026
 */

import XCTest
@testable import GraphiteCore
import GraphiteTestSupport
import Synchronization
@testable import GraphiteUI

/// A settings file that takes long to read holds up only what it says.
@MainActor
final class WorkspaceSettingsReadingTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    func testTheNoteItsFontsAndTheFileListShowWhileTheBookmarksAreStillInICloud() async throws {
        let vault = try testBed.makeVault(files: [
            "Lecture.md": "A lecture.\n",
            ".obsidian/appearance.json": #"{"baseFontSize": 21}"#,
            ".obsidian/app.json": #"{"tabSize": 7}"#,
            ".obsidian/templates.json": #"{"folder": "Models"}"#,
        ])
        let bookmarksFile = try FileThatWaitsToBeRead(at: vault.appendingPathComponent(".obsidian/bookmarks.json"))
        defer { bookmarksFile.stopWaiting() }
        let workspace = try testBed.isolatedDevice().makeWorkspace()

        let opening = Task { @MainActor in try await workspace.openFolderAsVault(vault) }
        try await waitUntil("the file list shows") { workspace.listings.hasListedRoot }
        try await testBed.open("Lecture.md", in: workspace)

        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.rawValue), ["Lecture.md"])
        XCTAssertEqual(workspace.markdownSession?.text, "A lecture.\n")
        XCTAssertEqual(workspace.appearance.settings.baseFontSize, 21)
        XCTAssertEqual(workspace.vaultSettings.tabSize, 7)
        try await waitUntil("the other settings are read") { workspace.templateSettings.folder == "Models" }
        bookmarksFile.stopWaiting()
        try await opening.value
    }

    /// A workspace on `vault` that has read none of its settings files yet, as while iCloud downloads them.
    private func workspace(on vault: URL, store: VaultStore? = nil) throws -> WorkspaceModel {
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        workspace.store = store ?? VaultStore(root: vault)
        return workspace
    }

    func testATextSizeChosenBeforeTheAppearanceFileIsReadLeavesTheVaultsThemeAndFonts() async throws {
        let vault = try testBed.makeVault(files: [
            ".obsidian/appearance.json": #"{"baseFontSize": 16, "cssTheme": "Minimal", "enabledCssSnippets": ["headings"], "textFontFamily": "Avenir Next"}"#,
        ])
        let workspace = try workspace(on: vault)

        workspace.appearance.setBaseFontSize(20)
        await workspace.appearance.saveNow()

        XCTAssertNil(workspace.errorMessage)
        let written = try await VaultStore(root: vault).appearance()
        XCTAssertEqual(written.baseFontSize, 20)
        XCTAssertEqual(written.cssTheme, "Minimal")
        XCTAssertEqual(written.enabledCssSnippets, ["headings"])
        XCTAssertEqual(written.textFontFamilies.families, ["Avenir Next"])
    }

    func testATextSizeStaysWhenTheAppearanceFileIsReadWhileItIsWritten() async throws {
        let vault = try testBed.makeVault(files: [".obsidian/appearance.json": #"{"baseFontSize": 16, "cssTheme": "Minimal"}"#])
        let workspace = try workspace(on: vault)
        let appearanceInTheFile = try await VaultStore(root: vault).appearance()

        workspace.appearance.setBaseFontSize(20)
        // Runs up to its wait for the store at once; what the file said before is shown meanwhile.
        let saving = Task.immediate { @MainActor in await workspace.appearance.saveNow() }
        workspace.appearance.show(appearanceInTheFile)
        await saving.value

        XCTAssertEqual(workspace.appearance.baseFontSize, 20)
        XCTAssertEqual(workspace.appearance.settings.cssTheme, "Minimal")
    }

    /// The save delay ends while iCloud still downloads the file, whose first reading is under way.
    func testATextSizeWrittenWhileTheFirstReadingIsAwaitedLeavesTheVaultsTheme() async throws {
        let vault = try testBed.makeVault(files: [".obsidian/appearance.json": #"{"baseFontSize": 16, "cssTheme": "Minimal"}"#])
        let isDownloaded = DispatchSemaphore(value: 0), readingCount = Mutex(0)
        let workspace = try workspace(on: vault, store: VaultStore(root: vault, readContents: { location in
            readingCount.withLock { count in count += 1 }
            isDownloaded.wait()
            isDownloaded.signal()
            return try Data(contentsOf: location)
        }))

        let firstReading = Task { @MainActor in await workspace.appearance.reload() }
        try await waitUntil("the file is awaited") { readingCount.withLock { count in count } == 1 }
        workspace.appearance.setBaseFontSize(20)
        let saving = Task.immediate { @MainActor in await workspace.appearance.saveNow() }
        isDownloaded.signal()
        await firstReading.value
        await saving.value

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.appearance.baseFontSize, 20)
        XCTAssertEqual(workspace.appearance.settings.cssTheme, "Minimal")
        let written = try await VaultStore(root: vault).appearance()
        XCTAssertEqual(written.baseFontSize, 20)
        XCTAssertEqual(written.cssTheme, "Minimal")
    }

    /// ⌘+ pressed again while a change before it is written, as the settings are read again.
    func testATextSizeChangedAsTheOneBeforeIsWrittenIsNotTakenBack() async throws {
        let vault = try testBed.makeVault(files: [".obsidian/appearance.json": #"{"baseFontSize": 16, "cssTheme": "Minimal"}"#])
        let workspace = try workspace(on: vault)
        await workspace.appearance.reload()

        workspace.appearance.setBaseFontSize(17)
        // Runs up to its wait for the first change to be written.
        let reading = Task.immediate { @MainActor in await workspace.appearance.reload() }
        workspace.appearance.setBaseFontSize(18)
        await reading.value
        await workspace.appearance.saveNow()

        XCTAssertEqual(workspace.appearance.baseFontSize, 18)
        let written = try await VaultStore(root: vault).appearance()
        XCTAssertEqual(written.baseFontSize, 18)
    }

    func testATextSizeThatCouldNotBeSavedIsSavedOnceTheFileCanBeRead() async throws {
        let vault = try testBed.makeVault(files: [".obsidian/appearance.json": #"{"baseFontSize": 16, "cssTheme": "Minimal"}"#])
        let isOffline = Mutex(true)
        let workspace = try workspace(on: vault, store: VaultStore(root: vault, readContents: { location in
            if isOffline.withLock({ isOffline in isOffline }) { throw CocoaError(.fileReadUnknown) }
            return try Data(contentsOf: location)
        }))

        workspace.appearance.setBaseFontSize(20)
        await workspace.appearance.saveNow()
        XCTAssertNotNil(workspace.errorMessage)
        isOffline.withLock { isOffline in isOffline = false }
        await workspace.appearance.reload()

        XCTAssertEqual(workspace.appearance.baseFontSize, 20)
        XCTAssertEqual(workspace.appearance.settings.cssTheme, "Minimal")
        let written = try await VaultStore(root: vault).appearance()
        XCTAssertEqual(written.baseFontSize, 20)
        XCTAssertEqual(written.cssTheme, "Minimal")
    }

    /// The Properties panel shows no choices while their file cannot be read, and a first one made there stood for all of them.
    func testAPropertysChoicesThatCouldNotBeReadAreNotWrittenOver() async throws {
        let vault = try testBed.makeVault(files: ["Note.md": ""])
        let choicesInTheFile = PropertyChoiceSet.starting(style: .status, withValues: ["to read", "done"])
        try await VaultStore(root: vault).updatePropertyChoices { list in list.setChoices(choicesInTheFile, forKey: "status") }
        let isOffline = Mutex(true)
        let store = VaultStore(root: vault, readContents: { location in
            if isOffline.withLock({ isOffline in isOffline }) { throw CocoaError(.fileReadUnknown) }
            return try Data(contentsOf: location)
        })
        let book = PropertyChoiceBook()
        await book.reload(from: store)
        XCTAssertNil(book.choices(forKey: "status", in: store))
        isOffline.withLock { isOffline in isOffline = false }

        do {
            try await book.save(.starting(style: .status, withValues: ["new"]), forKey: "status", in: store)
            XCTFail("The file's choices would be gone.")
        } catch {}
        XCTAssertEqual(book.choices(forKey: "status", in: store), choicesInTheFile)
        try await book.save(choicesInTheFile.adding("new"), forKey: "status", in: store)
        let written = try await store.propertyChoices()
        XCTAssertEqual(written.choices(forKey: "status"), choicesInTheFile.adding("new"))
    }

    func testASettingChangedBeforeTheVaultsFileIsReadTakesNothingFromTheOthers() async throws {
        let vault = try testBed.makeVault(files: [".obsidian/app.json": #"{"tabSize": 7, "attachmentFolderPath": "Files"}"#])
        let workspace = try workspace(on: vault)
        let settingsInTheFile = try await VaultStore(root: vault).settings()
        var changedSettings = workspace.vaultSettings
        changedSettings.usesStrictLineBreaks.toggle()

        // The file is read while the change is written.
        let saving = Task.immediate { @MainActor in await workspace.updateVaultSettings(changedSettings) }
        workspace.vaultSettings = settingsInTheFile
        await saving.value

        XCTAssertEqual(workspace.vaultSettings.usesStrictLineBreaks, changedSettings.usesStrictLineBreaks)
        XCTAssertEqual(workspace.vaultSettings.tabSize, 7)
        XCTAssertEqual(workspace.vaultSettings.attachmentLocation, .specifiedFolder("Files"))
    }

    func testATemplatesSettingChangedWhileTheDailyNotesFileIsAwaitedStays() async throws {
        let vault = try testBed.makeVault(files: [".obsidian/templates.json": #"{"folder": "Before"}"#])
        let dailyNotesFile = try FileThatWaitsToBeRead(at: vault.appendingPathComponent(".obsidian/daily-notes.json"))
        defer { dailyNotesFile.stopWaiting() }
        let workspace = try workspace(on: vault)
        let store = try XCTUnwrap(workspace.store)

        let reading = Task { @MainActor in await workspace.reloadVaultSettings() }
        try await waitUntil("the templates settings show") { workspace.templateSettings.folder == "Before" }
        await workspace.updateTemplateSettings(TemplateSettings(folder: "After"), in: store, changedFrom: workspace.templateSettings)
        dailyNotesFile.stopWaiting()
        await reading.value

        XCTAssertEqual(workspace.templateSettings.folder, "After")
    }

    func testSettingsStillBeingReadAreNeverWrittenOver() async throws {
        let templates = #"{"folder": "Models", "dateFormat": "DD.MM.YYYY"}"#, dailyNotes = #"{"folder": "Journal", "format": "DD.MM.YYYY"}"#
        let vault = try testBed.makeVault(files: [".obsidian/templates.json": templates, ".obsidian/daily-notes.json": dailyNotes])
        let workspace = try workspace(on: vault)
        let store = try XCTUnwrap(workspace.store)
        workspace.forgetSettingsOfVaultBeingLeft()

        await workspace.updateTemplateSettings(TemplateSettings(timeFormat: "HH.mm"), in: store, changedFrom: workspace.templateSettings)
        XCTAssertNotNil(workspace.errorMessage)
        await workspace.updateDailyNoteSettings(DailyNoteSettings(template: "Day"), in: store, changedFrom: workspace.dailyNoteSettings)

        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent(".obsidian/templates.json"), encoding: .utf8), templates)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent(".obsidian/daily-notes.json"), encoding: .utf8), dailyNotes)

        await workspace.rereadTemplateSettings()
        await workspace.rereadDailyNoteSettings()
        XCTAssertEqual(workspace.templateSettings.folder, "Models", "What the file says shows once it is read.")
        XCTAssertEqual(workspace.dailyNoteSettings.folder, "Journal")
    }

    func testAVaultWithoutAnObsidianFolderSavesItsFirstSettings() async throws {
        let vault = try testBed.makeVault(files: ["Note.md": ""])
        let workspace = try workspace(on: vault)
        let store = try XCTUnwrap(workspace.store)
        workspace.forgetSettingsOfVaultBeingLeft()
        await workspace.reloadVaultSettings()

        await workspace.updateTemplateSettings(TemplateSettings(folder: "Models"), in: store, changedFrom: workspace.templateSettings)
        await workspace.updateDailyNoteSettings(DailyNoteSettings(folder: "Journal"), in: store, changedFrom: workspace.dailyNoteSettings)
        workspace.appearance.setBaseFontSize(20)
        await workspace.appearance.saveNow()

        XCTAssertNil(workspace.errorMessage)
        let templates = try await VaultStore(root: vault).templateSettings(), dailyNotes = try await VaultStore(root: vault).dailyNoteSettings()
        let appearance = try await VaultStore(root: vault).appearance()
        XCTAssertEqual(templates.folder, "Models")
        XCTAssertEqual(dailyNotes.folder, "Journal")
        XCTAssertEqual(appearance.baseFontSize, 20)
    }

    /// iCloud could not download the files, as without a connection: their dates stay, and they are told of once.
    func testSettingsFilesThatCouldNotBeReadAreReadAgainWhenTheWindowComesToTheFront() async throws {
        let vault = try testBed.makeVault(files: [
            ".obsidian/app.json": #"{"tabSize": 7}"#, ".obsidian/appearance.json": #"{"baseFontSize": 21}"#,
            ".obsidian/bookmarks.json": #"{"items": [{"type": "file", "path": "Note.md"}]}"#, ".obsidian/templates.json": #"{"folder": "Models"}"#,
        ])
        let isOffline = Mutex(true)
        let store = VaultStore(root: vault, readContents: { location in
            if isOffline.withLock({ isOffline in isOffline }) { throw CocoaError(.fileReadUnknown) }
            return try Data(contentsOf: location)
        })
        let workspace = try workspace(on: vault, store: store)

        await workspace.reloadVaultSettings()
        XCTAssertNotNil(workspace.errorMessage)
        workspace.messages = WindowMessages() // All of them read: each file has its own.
        await workspace.refreshAfterComingToFront()
        XCTAssertNil(workspace.errorMessage, "What is known is not told again.")

        isOffline.withLock { isOffline in isOffline = false }
        await workspace.refreshAfterComingToFront()
        XCTAssertEqual(workspace.vaultSettings.tabSize, 7)
        XCTAssertEqual(workspace.appearance.settings.baseFontSize, 21)
        XCTAssertEqual(workspace.bookmarks.items.count, 1)
        XCTAssertEqual(workspace.templateSettings.folder, "Models")
        XCTAssertNotNil(workspace.settingsFilesRevisionAtLastReading, "Read once more, not at every return.")
    }

    func testShortcutsThatCouldNotBeReadAreReadAgainWhenTheWindowComesToTheFront() async throws {
        let vault = try testBed.makeVault(files: [".obsidian/hotkeys.json": #"{"app:toggle-left-sidebar": []}"#])
        let isOffline = Mutex(true)
        let store = VaultStore(root: vault, readContents: { location in
            if location.lastPathComponent == "hotkeys.json", isOffline.withLock({ isOffline in isOffline }) { throw CocoaError(.fileReadUnknown) }
            return try Data(contentsOf: location)
        })
        let workspace = try workspace(on: vault, store: store)

        await workspace.reloadVaultSettings()
        XCTAssertNotNil(workspace.keyboardShortcuts.fileReading.unreadableReason)
        isOffline.withLock { isOffline in isOffline = false }
        await workspace.refreshAfterComingToFront()
        XCTAssertNil(workspace.keyboardShortcuts.fileReading.unreadableReason)
    }

    func testBookmarkingBeforeTheBookmarksAreReadAddsNoSecondBookmark() async throws {
        let vault = try testBed.makeVault(files: [
            "Note.md": "", "Folder/Other.md": "",
            ".obsidian/bookmarks.json": #"{"items": [{"type": "file", "path": "Note.md"}, {"type": "search", "query": "tag:#exam"}]}"#,
        ])
        let workspace = try workspace(on: vault)

        await workspace.toggleBookmark(try VaultPath("Note.md"))
        XCTAssertEqual(workspace.bookmarks.items.count, 2)
        workspace.bookmarks = BookmarkList()
        await workspace.bookmarkSearch("tag:#exam")
        XCTAssertEqual(workspace.bookmarks.items.count, 2)
        workspace.bookmarks = BookmarkList()
        await workspace.toggleBookmark(try VaultPath("Folder/Other.md"))
        XCTAssertEqual(workspace.bookmarks.items.count, 3)
    }
}
