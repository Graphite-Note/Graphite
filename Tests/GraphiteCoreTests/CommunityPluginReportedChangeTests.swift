/**
 * File: CommunityPluginReportedChangeTests.swift
 * ----------------------------------------------
 * Layer: Core tests
 * Description: What the plugins' runtime is told of a file changed outside it: its size and dates, or that it must ask.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

final class CommunityPluginReportedChangeTests: XCTestCase {
    func testAFileIsToldWithItsSizeAndDatesAsAStatGivesThem() throws {
        let vault = try TemporaryVault.make(for: self)
        let location = try vault.writeFile("Folder/Note.md", text: "some text")
        let modified = Date(timeIntervalSince1970: 1_700_000_000.25)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: location.path)

        let message = CommunityPluginReportedChange(path: "Folder/Note.md", root: vault.root).message
        XCTAssertEqual(message["path"] as? String, "Folder/Note.md")
        XCTAssertNil(message["isReloadNeeded"])
        let stat = try XCTUnwrap(message["stat"] as? [String: Any])
        XCTAssertEqual(stat["size"] as? Int, 9)
        XCTAssertEqual(stat["isFolder"] as? Bool, false)
        XCTAssertEqual(stat["modified"] as? Double, 1_700_000_000_250)

        let folder = try XCTUnwrap(CommunityPluginReportedChange(path: "Folder", root: vault.root).message["stat"] as? [String: Any])
        XCTAssertEqual(folder["isFolder"] as? Bool, true)
    }

    func testTheRuntimeAsksForItselfAboutWhatCannotBeRead() throws {
        let vault = try TemporaryVault.make(for: self)
        for path in ["Gone.md", "../Outside.md"] {
            let message = CommunityPluginReportedChange(path: path, root: vault.root).message
            XCTAssertEqual(message["path"] as? String, path)
            XCTAssertNil(message["stat"], path)
            XCTAssertEqual(message["isReloadNeeded"] as? Bool, true, path)
        }
    }
}
