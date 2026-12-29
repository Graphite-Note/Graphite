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
            store: { [weak self] in self?.store }, plugins: { nil }, accentHex: { GraphiteTheme.defaultAccentHex },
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
