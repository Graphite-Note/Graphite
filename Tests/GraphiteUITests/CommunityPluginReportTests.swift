/**
 * File: CommunityPluginReportTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The address of the form that reports a community plugin, the plugin's page, and the privacy policy's address.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteFixtures
@testable import GraphiteUI

final class CommunityPluginReportTests: XCTestCase {
    private func entry(name: String = "Tasks", repository: String = "author/tasks") -> CommunityPluginDirectoryEntry {
        CommunityPluginDirectoryEntry(id: "tasks-plugin", name: name, author: "Author", description: "Lists tasks.", repo: repository)
    }

    /// The form's fields as the site reads them: a plus sign in a query stands for a space.
    private func fields(of address: URL) throws -> [String: String] {
        let query = try XCTUnwrap(URLComponents(url: address, resolvingAgainstBaseURL: false)?.percentEncodedQuery)
        return Dictionary(uniqueKeysWithValues: query.split(separator: "&").map { field in
            let parts = field.split(separator: "=", maxSplits: 1).map { part in
                part.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? ""
            }
            return (parts[0], parts.count > 1 ? parts[1] : "")
        })
    }

    func testAReportFromTheDirectoryNamesThePlugin() throws {
        let address = try XCTUnwrap(CommunityPluginReport(entry: entry()).formAddress)
        XCTAssertTrue(address.absoluteString.hasPrefix("https://github.com/Graphite-Note/Graphite/issues/new?"))
        XCTAssertEqual(try fields(of: address), ["template": "plugin_report.yml", "title": "Plugin report: Tasks", "plugin": "Tasks (tasks-plugin)"])
    }

    func testAReportOfAnInstalledPluginNamesItsVersion() throws {
        let manifest = try CommunityPluginManifest(manifestData: Data(#"{"id": "tasks-plugin", "name": "Tasks", "version": "7.1.0"}"#.utf8))
        let address = try XCTUnwrap(CommunityPluginReport(manifest: manifest).formAddress)
        XCTAssertEqual(try fields(of: address)["plugin"], "Tasks (tasks-plugin), version 7.1.0")
    }

    func testANameWithSignsOfAnAddressStaysOneField() throws {
        let name = "C++ & Notes = 100% #1 日本"
        let address = try XCTUnwrap(CommunityPluginReport(entry: entry(name: name)).formAddress)
        XCTAssertEqual(try fields(of: address)["title"], "Plugin report: " + name)
        XCTAssertEqual(try fields(of: address).count, 3)
    }

    func testAVeryLongNameIsCutShort() throws {
        let address = try XCTUnwrap(CommunityPluginReport(entry: entry(name: String(repeating: "a", count: 5_000))).formAddress)
        XCTAssertLessThan(address.absoluteString.count, 600)
    }

    /// The form the address asks for, and the field it fills in, are in the repository.
    func testTheRepositoryHasTheForm() throws {
        let form = try String(contentsOf: FixtureFolders.repositoryRoot.appendingPathComponent(".github/ISSUE_TEMPLATE/plugin_report.yml"), encoding: .utf8)
        XCTAssertTrue(form.contains("id: plugin\n"))
    }

    func testAPluginsPageIsItsRepository() {
        XCTAssertEqual(entry().repositoryPage?.absoluteString, "https://github.com/author/tasks")
        XCTAssertNil(entry(repository: "author/tasks/../../elsewhere").repositoryPage)
    }

    func testThePrivacyPolicyIsThePageInTheRepository() throws {
        XCTAssertEqual(ProjectAddresses.privacyPolicy?.absoluteString, "https://github.com/Graphite-Note/Graphite/blob/main/PRIVACY.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: FixtureFolders.repositoryRoot.appendingPathComponent("PRIVACY.md").path))
    }

    @MainActor func testTurningPluginsOnSaysTheyHaveNoAgeRating() {
        XCTAssertTrue(CommunityPluginTurningOn.question(naming: ["Tasks"]).contains("no age rating"))
    }
}
