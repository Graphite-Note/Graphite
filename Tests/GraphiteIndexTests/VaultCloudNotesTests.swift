/**
 * File: VaultCloudNotesTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Notes the index found in the cloud are asked for and read once they arrive, so a base's property filter
 *              finds them without the note being opened (Docs/Bases-speed-todo.md section 1).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

import XCTest
import Synchronization
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class VaultCloudNotesTests: XCTestCase {
    func testANoteInTheCloudIsAskedForAndReachesAPropertyFilterOnceItArrives() async throws {
        let vault = try TemporaryVault.make(prefix: "CloudNotesVault", for: self).root
        try Data("---\ntype: restaurant\n---\nMade on another device.\n".utf8).write(to: vault.appendingPathComponent("Sushi.md"))
        try Data("---\ntype: restaurant\n---\nOn this device.\n".utf8).write(to: vault.appendingPathComponent("Pizza.md"))
        try Data("%PDF-1.4\n".utf8).write(to: vault.appendingPathComponent("Menu.pdf"))
        let inTheCloud = Mutex<Set<String>>(["Sushi.md", "Menu.pdf"])
        let askedFor = Mutex<[String]>([])
        let status = CloudFileStatus(isNotDownloaded: { location in inTheCloud.withLock { names in names.contains(location.lastPathComponent) } },
                                     isDatalessPlaceholder: { location in inTheCloud.withLock { names in names.contains(location.lastPathComponent) } },
                                     requestDownload: { location in askedFor.withLock { names in names.append(location.lastPathComponent) } })
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: status)
        _ = try await index.reconcile(root: vault)
        let restaurants = BaseRecordPrefilter(requirements: [.hasAnyProperty(["type"])])
        func restaurantNames() async throws -> [String] { try await index.baseRecords(matching: restaurants).records.map(\.path.rawValue) }
        let restaurantsBefore = try await restaurantNames()
        XCTAssertEqual(restaurantsBefore, ["Pizza.md"], "A note in the cloud has no properties in the index.")

        let notes = try await index.notesInTheCloud()
        XCTAssertEqual(notes, [try VaultPath("Sushi.md")], "Only notes are asked for, never a PDF.")
        index.requestDownloads(ofNotes: notes, root: vault)
        XCTAssertEqual(askedFor.withLock { names in names }, ["Sushi.md"])
        let beforeArrival = try await index.readNotesNowOnThisDevice(notes, root: vault)
        XCTAssertNil(beforeArrival, "Nothing is read while the note is still in the cloud.")

        inTheCloud.withLock { names in _ = names.remove("Sushi.md") }
        let arrivalOrNothing = try await index.readNotesNowOnThisDevice(notes, root: vault)
        let arrival = try XCTUnwrap(arrivalOrNothing)

        XCTAssertEqual(arrival.notes, notes)
        XCTAssertTrue(arrival.change.changedStructure, "Its properties came, so bases and the property list follow.")
        let restaurantsAfter = try await restaurantNames()
        XCTAssertEqual(restaurantsAfter, ["Pizza.md", "Sushi.md"])
        let notesStillInTheCloud = try await index.notesInTheCloud()
        XCTAssertEqual(notesStillInTheCloud, [])
    }
}
