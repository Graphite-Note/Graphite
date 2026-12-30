/**
 * File: IsolatedDeviceStateTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The preferences made for one test: shared by name as an app's are, kept in the temporary folder and not in
 *              the Preferences folder of the machine, and gone after the test.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import GraphiteTestSupport
import XCTest

final class IsolatedDeviceStateTests: XCTestCase {
    /// Emptied suites with plain names had left 468,395 files in one Mac's Preferences folder (HUNT-2151).
    func testTheSuiteHasItsFileInTheTemporaryFolderUntilItIsRemoved() throws {
        let state = try IsolatedDeviceState(prefix: "IsolatedDeviceStateTests")
        let folder = URL(fileURLWithPath: state.suiteName).deletingLastPathComponent()
        let otherFolder = try TemporaryVault.make(for: self).root
        XCTAssertEqual(folder.deletingLastPathComponent().path, otherFolder.deletingLastPathComponent().path, "Beside a test's other folders.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
        state.preferences.set("kept", forKey: "choice")
        XCTAssertEqual(UserDefaults(suiteName: state.suiteName)?.string(forKey: "choice"), "kept", "A second launch reads what the first one wrote.")

        state.remove()

        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertNil(UserDefaults(suiteName: state.suiteName)?.object(forKey: "choice"))
    }

    func testTwoSuitesOfOnePrefixShareNothing() throws {
        let first = try IsolatedDeviceState.make(for: self), second = try IsolatedDeviceState.make(for: self)
        first.preferences.set(1, forKey: "choice")
        XCTAssertNil(second.preferences.object(forKey: "choice"))
    }
}
