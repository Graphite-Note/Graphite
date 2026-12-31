/**
 * File: FormerPostgreSQLMirrorTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: A device with settings of the PostgreSQL Mirror, a core plugin until 2026-12-31: they are read without harm,
 *              stay as they were, and decide who reads in Settings where it went.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class FormerPostgreSQLMirrorTests: XCTestCase {
    /// As the last build with the plugin wrote it.
    private static let storedConfiguration = Data(
        #"{"host":"db.example.org","port":5432,"databaseName":"notes","userName":"student","schemaName":"graphite","transportSecurity":"verified"}"#.utf8)
    private var device: IsolatedWorkspaceDevice!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
    }

    override func tearDown() async throws {
        device = nil
    }

    func testAFreshDeviceIsNotToldOfTheMirror() {
        XCTAssertFalse(GraphitePreferences(defaults: device.defaults).hasUsedPostgreSQLMirror)
    }

    func testADeviceThatOnlyUsesOtherPluginsIsNotToldOfTheMirror() {
        let preferences = GraphitePreferences(defaults: device.defaults)
        preferences.setEnabled(.mathSnippets, true)
        preferences.setEnabled(.graph, false)

        XCTAssertFalse(preferences.hasUsedPostgreSQLMirror)
        XCTAssertEqual(device.defaults.stringArray(forKey: "GraphiteEnabledCorePlugins"), ["mathSnippets"])
    }

    func testADeviceThatTurnedTheMirrorOnIsToldAndKeepsItsOtherPlugins() {
        device.defaults.set(["mathSnippets", "postgreSQLMirror"], forKey: "GraphiteEnabledCorePlugins")
        device.defaults.set(["graph"], forKey: "GraphiteDisabledCorePlugins")

        let preferences = GraphitePreferences(defaults: device.defaults)

        XCTAssertTrue(preferences.hasUsedPostgreSQLMirror)
        XCTAssertEqual(preferences.corePluginSwitches, CorePluginSwitches(turnedOff: [.graph], turnedOn: [.mathSnippets]))
    }

    /// Another switch writes the list again, which must not take the mirror's name out of it.
    func testTheMirrorsNameStaysInTheListWhenAnotherPluginIsSwitched() {
        device.defaults.set(["postgreSQLMirror"], forKey: "GraphiteEnabledCorePlugins")
        let preferences = GraphitePreferences(defaults: device.defaults)

        preferences.setEnabled(.calendarCopy, true)
        XCTAssertEqual(device.defaults.stringArray(forKey: "GraphiteEnabledCorePlugins"), ["calendarCopy", "postgreSQLMirror"])
        preferences.setEnabled(.calendarCopy, false)

        XCTAssertEqual(device.defaults.stringArray(forKey: "GraphiteEnabledCorePlugins"), ["postgreSQLMirror"])
        XCTAssertTrue(GraphitePreferences(defaults: device.defaults).hasUsedPostgreSQLMirror)
    }

    func testADeviceThatSetTheMirrorUpAndTurnedItOffIsToldAndItsSettingsStay() async throws {
        device.defaults.set(Self.storedConfiguration, forKey: "GraphitePostgreSQLMirrorConfiguration")
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "FormerMirrorVault", for: self).root)

        workspace.setCorePluginEnabled(.slides, false)

        XCTAssertTrue(workspace.preferences.hasUsedPostgreSQLMirror)
        XCTAssertEqual(device.defaults.data(forKey: "GraphitePostgreSQLMirrorConfiguration"), Self.storedConfiguration)
    }

    func testSettingsWithoutAServerOrThatCannotBeReadCountAsNotSetUp() {
        for stored in [#"{"host":" ","port":5432}"#, "{}", "not JSON"] {
            device.defaults.set(Data(stored.utf8), forKey: "GraphitePostgreSQLMirrorConfiguration")
            XCTAssertFalse(GraphitePreferences(defaults: device.defaults).hasUsedPostgreSQLMirror, stored)
        }
    }

    func testTheRowNamesTheSeparateProgramAndLinksToItsLatestRelease() {
        XCTAssertEqual(ProjectAddresses.postgreSQLMirrorLatestRelease?.absoluteString, "https://github.com/Graphite-Note/PostgreSQLMirror/releases/latest")
        XCTAssertTrue(FormerPostgreSQLMirror.explanation.contains("a separate program"), FormerPostgreSQLMirror.explanation)
    }
}
