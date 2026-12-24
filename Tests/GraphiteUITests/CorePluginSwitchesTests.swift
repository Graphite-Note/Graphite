/**
 * File: CorePluginSwitchesTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Which core plugins are on: each plugin's default, what the person turned off or on, and lists that name a
 *              plugin Graphite no longer has.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.6
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

/// Which core plugins are on: each plugin's default, what Settings changes in the two
/// recorded lists (`GraphiteDisabledCorePlugins` and `GraphiteEnabledCorePlugins`, `ST-04`),
/// and that a fresh device starts with the plugins that are off by default off and every other one on.
@MainActor
final class CorePluginSwitchesTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
    }

    override func tearDown() async throws {
        device = nil
    }

    func testAFreshDeviceHasThePostgreSQLMirrorCalendarCopyAndMathSnippetsOffAndEveryOtherPluginOn() {
        let preferences = device.makeServices().preferences

        XCTAssertFalse(preferences.isEnabled(.postgreSQLMirror))
        XCTAssertFalse(preferences.isEnabled(.calendarCopy))
        XCTAssertFalse(preferences.isEnabled(.mathSnippets))
        XCTAssertFalse(preferences.isEnabled(.recordingTranscripts))
        for plugin in CorePlugin.allCases where ![.postgreSQLMirror, .calendarCopy, .mathSnippets, .recordingTranscripts].contains(plugin) {
            XCTAssertTrue(preferences.isEnabled(plugin), "\(plugin.rawValue) is on until it is turned off.")
        }
    }

    func testOnlyThePostgreSQLMirrorCalendarCopyMathSnippetsAndTranscriptsAreOffByDefault() {
        let offByDefault = CorePlugin.allCases.filter { plugin in !plugin.isEnabledByDefault }

        XCTAssertEqual(offByDefault, [.calendarCopy, .postgreSQLMirror, .mathSnippets, .recordingTranscripts],
                       "The mirror sends notes to a server, and Calendar Copy writes the person's calendars, only once the person turns them on.")
    }

    func testTurningMathSnippetsOnStoresItInTheEnabledListAndAnotherLaunchReadsItBack() {
        let preferences = device.makeServices().preferences

        preferences.setEnabled(.mathSnippets, true)

        XCTAssertEqual(device.defaults.stringArray(forKey: "GraphiteEnabledCorePlugins"), ["mathSnippets"])
        XCTAssertEqual(device.defaults.stringArray(forKey: "GraphiteDisabledCorePlugins"), [], "Math Snippets is never recorded as turned off.")
        XCTAssertTrue(preferences.isEnabled(.mathSnippets))
        XCTAssertTrue(GraphitePreferences(defaults: device.defaults).isEnabled(.mathSnippets))
    }

    func testTurningMathSnippetsOffAgainRemovesItFromTheEnabledList() {
        let preferences = device.makeServices().preferences
        preferences.setEnabled(.mathSnippets, true)

        preferences.setEnabled(.mathSnippets, false)

        XCTAssertEqual(device.defaults.stringArray(forKey: "GraphiteEnabledCorePlugins"), [])
        XCTAssertEqual(device.defaults.stringArray(forKey: "GraphiteDisabledCorePlugins"), [], "Off is its default, so nothing is recorded as turned off.")
        XCTAssertFalse(GraphitePreferences(defaults: device.defaults).isEnabled(.mathSnippets))
    }

    func testAPluginThatIsOnByDefaultTurnedOffIsStoredInTheDisabledListOnly() {
        let preferences = device.makeServices().preferences

        preferences.setEnabled(.graph, false)

        XCTAssertEqual(device.defaults.stringArray(forKey: "GraphiteDisabledCorePlugins"), ["graph"])
        XCTAssertEqual(device.defaults.stringArray(forKey: "GraphiteEnabledCorePlugins"), [])
        XCTAssertFalse(GraphitePreferences(defaults: device.defaults).isEnabled(.graph))
    }

    /// A heading of the iPhone's Settings still named reading aloud after Read Aloud had left Graphite (2026-12-24).
    func testSettingsNamesNothingOfReadingAloud() {
        let groupTitles = CorePluginGroup.allCases.map(\.title)
        let pluginTexts = CorePlugin.allCases.flatMap { plugin in [plugin.title, plugin.summary, plugin.phoneTitle, plugin.phoneSummary] }
        XCTAssertEqual((groupTitles + pluginTexts).filter { text in text.localizedCaseInsensitiveContains("aloud") }, [])
    }

    /// Read Aloud left Graphite on 2026-12-22; a device that had it on still lists it.
    func testAPluginThatWasRemovedIsIgnoredInTheEnabledList() {
        device.defaults.set(["readAloud", "mathSnippets"], forKey: "GraphiteEnabledCorePlugins")

        let switches = CorePluginSwitches(storedIn: device.defaults)

        XCTAssertEqual(switches.turnedOn, [.mathSnippets])
        XCTAssertEqual(switches.turnedOff, [])
    }

    func testAnEnabledListWithOnlyAnUnknownPluginLeavesThePluginsOffByDefaultOff() {
        device.defaults.set(["aPluginThatWasRemoved"], forKey: "GraphiteEnabledCorePlugins")

        XCTAssertFalse(GraphitePreferences(defaults: device.defaults).isEnabled(.mathSnippets))
    }

    func testAPluginOnByDefaultListedAsEnabledStaysOnAndTurningItOffRemovesItFromThatList() {
        var switches = CorePluginSwitches(turnedOff: [], turnedOn: [.graph])
        XCTAssertTrue(switches.isEnabled(.graph))

        switches.setEnabled(.graph, false)

        XCTAssertEqual(switches.turnedOn, [])
        XCTAssertEqual(switches.turnedOff, [.graph])
    }
}
