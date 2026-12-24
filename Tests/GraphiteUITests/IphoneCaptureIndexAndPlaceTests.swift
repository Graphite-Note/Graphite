/**
 * File: IphoneCaptureIndexAndPlaceTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: The Add to Today's Note shortcut over a vault saved in the device's list, the words of the index's progress,
 *              the address that opens the vault in Files, and what Community Plugins says of each plugin's fit for the device.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class TodaysNoteShortcutTests: XCTestCase {
    private func defaultsHolding(vaultAt folder: URL, named name: String = "Study") throws -> UserDefaults {
        let suiteName = "TodaysNoteShortcutTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        var list = VaultList()
        list.recordOpening(name: name, location: try VaultLocator.location(forPickedFolder: folder), path: folder.path, at: .now)
        defaults.set(try JSONEncoder().encode(list), forKey: "GraphiteKnownVaults")
        return defaults
    }

    func testAddsALineToTodaysNoteOfTheVaultLastOpenedWithoutAnyWindow() async throws {
        let vault = try TemporaryVault.make(prefix: "ShortcutVault", files: [".obsidian/daily-notes.json": #"{"folder":"Daily","format":"YYYY-MM-DD"}"#], for: self)
        let defaults = try defaultsHolding(vaultAt: vault.root)
        let date = Date(timeIntervalSince1970: 1_796_000_000) // The test reads the note it names back, whatever the day.

        let outcome = try await TodaysNoteShortcut.add("Buy printer paper", defaults: defaults, openNotes: OpenNoteFiles(), date: date)

        let expectedName = MomentDateFormat.string(from: date, format: "YYYY-MM-DD")
        XCTAssertEqual(outcome, TodaysNoteShortcut.Outcome(vaultName: "Study", noteName: expectedName))
        let written = try String(contentsOf: vault.root.appendingPathComponent("Daily/\(expectedName).md"), encoding: .utf8)
        XCTAssertTrue(written.hasSuffix(" Buy printer paper\n"))
        XCTAssertTrue(written.hasPrefix("- "))
    }

    func testAnotherLineFollowsTheFirst() async throws {
        let vault = try TemporaryVault.make(prefix: "ShortcutVault", for: self)
        let defaults = try defaultsHolding(vaultAt: vault.root)
        let date = Date(timeIntervalSince1970: 1_796_000_000)
        try await TodaysNoteShortcut.add("one", defaults: defaults, openNotes: OpenNoteFiles(), date: date)
        try await TodaysNoteShortcut.add("two", defaults: defaults, openNotes: OpenNoteFiles(), date: date)
        let name = MomentDateFormat.string(from: date, format: "YYYY-MM-DD")
        let lines = try String(contentsOf: vault.root.appendingPathComponent("\(name).md"), encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasSuffix(" one") && lines[1].hasSuffix(" two"))
    }

    func testWithoutAVaultInTheListItSaysSo() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "TodaysNoteShortcutTests-empty-\(UUID().uuidString)"))
        do {
            try await TodaysNoteShortcut.add("x", defaults: defaults, openNotes: OpenNoteFiles(), date: Date(timeIntervalSince1970: 1_796_000_000))
            XCTFail("There is no vault")
        } catch let failure as TodaysNoteShortcut.Failure {
            XCTAssertEqual(failure, .noVault)
        }
    }

    func testWithDailyNotesTurnedOffItWritesNothing() async throws {
        let vault = try TemporaryVault.make(prefix: "ShortcutVault", for: self)
        let defaults = try defaultsHolding(vaultAt: vault.root)
        var switches = CorePluginSwitches(storedIn: defaults)
        switches.setEnabled(.dailyNotes, false)
        switches.store(in: defaults)
        do {
            try await TodaysNoteShortcut.add("x", defaults: defaults, openNotes: OpenNoteFiles(), date: Date(timeIntervalSince1970: 1_796_000_000))
            XCTFail("Daily Notes is off")
        } catch let failure as TodaysNoteShortcut.Failure {
            XCTAssertEqual(failure, .dailyNotesTurnedOff)
        }
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: vault.root.path).isEmpty)
    }

    func testTheVaultOpenedLastIsTheOneUsed() throws {
        let suiteName = "TodaysNoteShortcutTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        var list = VaultList()
        list.recordOpening(name: "Old", location: VaultLocation(anchor: .bookmark(Data("a".utf8))), path: "/a", at: Date(timeIntervalSince1970: 10))
        list.recordOpening(name: "New", location: VaultLocation(anchor: .bookmark(Data("b".utf8))), path: "/b", at: Date(timeIntervalSince1970: 20))
        defaults.set(try JSONEncoder().encode(list), forKey: "GraphiteKnownVaults")
        XCTAssertEqual(TodaysNoteShortcut.mostRecentlyOpenedVault(in: defaults)?.name, "New")
    }

    /// Seen on 2026-12-04 in the simulator: a vault in Graphite's iCloud Drive folder, run without iCloud, was answered with
    /// "Open the vault in Graphite once, then try again". It now says what to check.
    func testAnICloudDriveVaultThatCannotBeReachedSaysToCheckICloud() async throws {
        let suiteName = "TodaysNoteShortcutTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        var list = VaultList()
        // The package tests carry no iCloud entitlement, so Graphite's iCloud Drive folder is out of reach here.
        list.recordOpening(name: "Cloud Notes", location: VaultLocation(anchor: .applicationICloudDocuments, relativePath: "Cloud Notes"),
                           path: "/Cloud Notes", at: .now)
        defaults.set(try JSONEncoder().encode(list), forKey: "GraphiteKnownVaults")
        do {
            try await TodaysNoteShortcut.add("x", defaults: defaults, openNotes: OpenNoteFiles(), date: Date(timeIntervalSince1970: 1_796_000_000))
            XCTFail("Graphite's iCloud Drive folder cannot be reached")
        } catch let failure as TodaysNoteShortcut.Failure {
            XCTAssertEqual(failure, .vaultUnreachable(reason: try XCTUnwrap(GraphiteError.applicationICloudFolderUnavailable.errorDescription)))
            XCTAssertTrue(failure.message.contains("iCloud"))
        }
    }

    func testAVaultFolderThatWasDeletedSaysItCannotBeFound() async throws {
        let vault = try TemporaryVault.make(prefix: "ShortcutVault", for: self)
        let defaults = try defaultsHolding(vaultAt: vault.root)
        try FileManager.default.removeItem(at: vault.root)
        do {
            try await TodaysNoteShortcut.add("x", defaults: defaults, openNotes: OpenNoteFiles(), date: Date(timeIntervalSince1970: 1_796_000_000))
            XCTFail("The folder is gone")
        } catch let failure as TodaysNoteShortcut.Failure {
            guard case .vaultUnreachable(let reason) = failure else { return XCTFail("Expected the folder's reason, got \(failure)") }
            // The folder's name where Graphite's folder access says why, the vault's name where a bookmark failed to resolve.
            XCTAssertTrue(reason.contains(vault.root.lastPathComponent) || reason.contains("“Study”"), reason)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.root.path))
    }

    func testTheAnswerSaysWhatWasAddedToWhichNoteOfWhichVault() {
        let outcome = TodaysNoteShortcut.Outcome(vaultName: "Field Notes", noteName: "2026-12-04")
        XCTAssertEqual(outcome.confirmation(adding: "  Call the plumber \n"), "Added “Call the plumber” to 2026-12-04 in Field Notes.")
        XCTAssertEqual(outcome.confirmation(adding: "Shopping\nmilk\neggs"), "Added “Shopping” to 2026-12-04 in Field Notes.")
    }
}

final class IndexingProgressWordingTests: XCTestCase {
    func testSaysHowFarOfHowManyWhenTheSizeIsKnown() {
        XCTAssertEqual(IndexingProgressWording.message(for: IndexingProgress(examinedFiles: 3_412, expectedFiles: 8_000)),
                       "Indexing \(3_412.formatted()) of \(8_000.formatted()) files…")
        XCTAssertEqual(IndexingProgressWording.fraction(of: IndexingProgress(examinedFiles: 2_000, expectedFiles: 8_000)), 0.25)
    }

    func testSaysOnlyTheCountWhenTheSizeIsNotKnownOrWasPassed() {
        XCTAssertEqual(IndexingProgressWording.message(for: IndexingProgress(examinedFiles: 512, expectedFiles: nil)), "Indexing 512 files…")
        XCTAssertEqual(IndexingProgressWording.message(for: IndexingProgress(examinedFiles: 9_000, expectedFiles: 8_000)), "Indexing \(9_000.formatted()) files…")
        XCTAssertNil(IndexingProgressWording.fraction(of: IndexingProgress(examinedFiles: 512, expectedFiles: nil)))
        XCTAssertNil(IndexingProgressWording.fraction(of: IndexingProgress(examinedFiles: 9_000, expectedFiles: 8_000)))
    }
}

final class FilesAppLinkTests: XCTestCase {
    func testTheFolderOpensInFilesByItsFileAddressWithFilesScheme() throws {
        let address = try XCTUnwrap(FilesAppLink.url(forFolderAt: URL(fileURLWithPath: "/private/var/mobile/Library/Mobile Documents/iCloud~com~graphite~study/Documents/Recipes", isDirectory: true)))
        XCTAssertEqual(address.scheme, "shareddocuments")
        XCTAssertEqual(address.path, "/private/var/mobile/Library/Mobile Documents/iCloud~com~graphite~study/Documents/Recipes")
    }

    func testAnAddressThatIsNotAFileIsRefused() {
        XCTAssertNil(FilesAppLink.url(forFolderAt: URL(string: "https://example.com/folder")!))
    }

    func testThePlaceEndsWithTheVaultsOwnName() throws {
        var list = VaultList()
        list.recordOpening(name: "Recipes", location: VaultLocation(anchor: .applicationICloudDocuments, relativePath: "Recipes"), path: "/x", at: .now)
        let vault = try XCTUnwrap(list.vaults.first)
        XCTAssertEqual(FilesAppLink.readablePlace(of: vault, readableLocation: VaultList.readableLocation(of: vault, deviceName: "iPhone")),
                       "iCloud Drive › Graphite › Recipes")
        var local = VaultList()
        local.recordOpening(name: "Notes", location: VaultLocation(anchor: .applicationDocuments, relativePath: "Notes"), path: "/y", at: .now)
        let onDevice = try XCTUnwrap(local.vaults.first)
        XCTAssertEqual(FilesAppLink.readablePlace(of: onDevice, readableLocation: VaultList.readableLocation(of: onDevice, deviceName: "iPhone")),
                       "On My iPhone › Graphite › Notes")
    }
}

final class CommunityPluginPlatformWordingTests: XCTestCase {
    private func compatibility(isDesktopOnly: Bool, minimumVersion: String? = nil) throws -> CommunityPluginCompatibility {
        var manifest: [String: Any] = ["id": "sample", "name": "Sample", "version": "1.0.0", "isDesktopOnly": isDesktopOnly]
        minimumVersion.map { manifest["minAppVersion"] = $0 }
        let data = try JSONSerialization.data(withJSONObject: manifest)
        return CommunityPluginCompatibility.assess(manifest: try CommunityPluginManifest(manifestData: data), hasMainScript: true)
    }

    func testADesktopOnlyPluginSaysItDoesNotRunOnThisDevice() throws {
        let line = CommunityPluginPlatformWording.line(for: try compatibility(isDesktopOnly: true), deviceName: "iPhone")
        XCTAssertFalse(line.runsHere)
        XCTAssertEqual(line.text, "Desktop only: made for Obsidian's desktop app, so it does not run on this iPhone.")
    }

    func testAPluginThatLoadsSaysItRunsHere() throws {
        let plain = CommunityPluginPlatformWording.line(for: try compatibility(isDesktopOnly: false), deviceName: "iPhone")
        XCTAssertEqual(plain.text, "Runs on this iPhone.")
        XCTAssertTrue(plain.runsHere)
    }

    func testAPluginThatNeedsANewerApiCannotRun() throws {
        let line = CommunityPluginPlatformWording.line(for: try compatibility(isDesktopOnly: false, minimumVersion: "99.0.0"), deviceName: "iPhone")
        XCTAssertFalse(line.runsHere)
        XCTAssertEqual(line.text, "Cannot run on this iPhone.")
    }
}
