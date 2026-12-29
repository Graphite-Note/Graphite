/**
 * File: VaultAppearanceTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The vault's appearance shows, saves and reads its settings by itself, over a folder and no window.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// The appearance alone, over the settings file of a temporary folder: no workspace is made.
@MainActor
final class VaultAppearanceTests: XCTestCase {
    private static let settingsFile = ".obsidian/appearance.json"

    private var vault: TemporaryVault!
    private var store: VaultStore?
    private var readingProblems: [String?] = []
    private var savingFailures: [String] = []
    private var appearance: VaultAppearance!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "VaultAppearance", files: [Self.settingsFile: #"{"baseFontSize": 18, "cssTheme": "Minimal"}"#], for: self)
        store = VaultStore(root: vault.root)
        let preferences = GraphitePreferences(defaults: try IsolatedDeviceState.make(prefix: "VaultAppearance", for: self).preferences)
        appearance = VaultAppearance(preferences: preferences, connections: VaultAppearance.Connections(
            store: { [weak self] in self?.store }, folderAccess: { nil }, plugins: { nil }, accentHex: { GraphiteTheme.defaultAccentHex },
            readingEnded: { [weak self] problem in self?.readingProblems.append(problem) },
            savingFailed: { [weak self] message in self?.savingFailures.append(message) }))
    }

    func testReadingTheFileShowsItsSettings() async {
        await appearance.reload()
        XCTAssertEqual(appearance.baseFontSize, 18)
        XCTAssertEqual(appearance.settings.cssTheme, "Minimal")
        XCTAssertEqual(readingProblems, [nil])
    }

    func testAFileThatIsNotSettingsSaysSoAndChangesNothing() async throws {
        await appearance.reload()
        try vault.writeFile(Self.settingsFile, text: "not settings")
        await appearance.reload()
        XCTAssertEqual(appearance.baseFontSize, 18)
        XCTAssertEqual(readingProblems.count, 2)
        XCTAssertNotNil(readingProblems.last ?? nil)
    }

    func testAChangeShowsAtOnceAndIsWrittenWithoutTheOtherSettings() async throws {
        await appearance.reload()
        appearance.setBaseFontSize(21)
        XCTAssertEqual(appearance.baseFontSize, 21)
        XCTAssertTrue(try vault.readText(at: Self.settingsFile).contains("18"), "The change waits to come to rest.")

        // Obsidian chooses another theme before the change is written.
        try vault.writeFile(Self.settingsFile, text: #"{"baseFontSize": 18, "cssTheme": "Things"}"#)
        await appearance.saveNow()
        let written = try vault.readText(at: Self.settingsFile)
        XCTAssertTrue(written.contains("21"), written)
        XCTAssertTrue(written.contains("Things"), written)
        XCTAssertEqual(savingFailures, [])
    }

    func testTheVaultsFolderStaysWritableUntilTheFileIsWritten() async throws {
        // The window lets go of the folder as soon as the write has asked for it, as a window closed meanwhile does.
        var windowsAccess: FolderAccess? = FolderAccess(root: vault.root)
        weak let access = windowsAccess
        var wasHeldAfterWriting: [Bool] = []
        let preferences = GraphitePreferences(defaults: try IsolatedDeviceState.make(prefix: "VaultAppearanceClosing", for: self).preferences)
        let closingAppearance = VaultAppearance(preferences: preferences, connections: VaultAppearance.Connections(
            store: { [weak self] in self?.store },
            folderAccess: { defer { windowsAccess = nil }; return windowsAccess },
            plugins: { wasHeldAfterWriting.append(access != nil); return nil }, accentHex: { GraphiteTheme.defaultAccentHex },
            readingEnded: { _ in }, savingFailed: { message in XCTFail(message) }))
        await closingAppearance.reload()
        closingAppearance.setBaseFontSize(21)
        wasHeldAfterWriting = []
        await closingAppearance.saveNow()
        XCTAssertTrue(try vault.readText(at: Self.settingsFile).contains("21"))
        XCTAssertNil(windowsAccess)
        XCTAssertEqual(wasHeldAfterWriting, [true], "Plugins are told once the file is written.")
        XCTAssertNil(access, "Nothing keeps the folder open afterwards.")
    }

    func testChangesOfAVaultBeingLeftAreNotWrittenOnceForgotten() async throws {
        await appearance.reload()
        appearance.setBaseFontSize(21)
        appearance.forgetUnsavedChanges()
        await appearance.saveNow()
        XCTAssertTrue(try vault.readText(at: Self.settingsFile).contains("18"))
    }

    func testOnlyAnotherFontListResolvesTheFontsAgain() {
        var settings = ObsidianAppearance()
        settings.baseFontSize = 20
        appearance.show(settings)
        XCTAssertEqual(appearance.typography, .standard)
        settings.textFontFamilies = FontFamilyList(families: ["Georgia"])
        appearance.show(settings)
        XCTAssertEqual(appearance.typography.textFamily, .installed("Georgia"))
    }

    func testTheFontSizeStaysWithinTheSizesDrawn() async {
        await appearance.reload()
        appearance.setBaseFontSize(10_000)
        XCTAssertEqual(appearance.baseFontSize, NoteFontSize.clamped(10_000))
        appearance.resetBaseFontSize()
        XCTAssertEqual(appearance.baseFontSize, NoteFontSize.defaultSize)
        appearance.adjustBaseFontSize(bySteps: 2)
        XCTAssertEqual(appearance.baseFontSize, NoteFontSize.defaultSize + 2)
        appearance.forgetUnsavedChanges()
    }

    func testWithoutAVaultNothingChanges() {
        store = nil
        appearance.setBaseFontSize(21)
        XCTAssertEqual(appearance.baseFontSize, NoteFontSize.defaultSize)
        XCTAssertFalse(appearance.offersTextSizeKeys)
    }

    func testNotesKeepGraphitesLookWithoutAThemeFile() async {
        await appearance.reload()
        await appearance.theme.refresh()
        XCTAssertNil(appearance.theme.style, "The vault names a theme it does not have.")
        XCTAssertNil(appearance.theme.lastInputs)
    }
}
