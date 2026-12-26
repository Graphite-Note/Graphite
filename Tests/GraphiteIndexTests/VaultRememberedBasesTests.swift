/**
 * File: VaultRememberedBasesTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: What the index remembers of the vault's bases, for when iCloud takes one off the device.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import Synchronization
import XCTest
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class VaultRememberedBasesTests: XCTestCase {
    private static let firstText = "views:\n  - type: table\n    name: First\n"
    private static let secondText = "views:\n  - type: table\n    name: Second view\n"

    private struct IndexedVault {
        let index: VaultIndex
        let root: URL
        let namesInTheCloud: NamesInTheCloud

        func remembered(_ path: String) async throws -> RememberedBase? { try await index.rememberedBase(at: try VaultPath(path), root: root) }

        func scanAndRemember() async throws {
            _ = try await index.reconcile(root: root)
            try await index.rememberBasesOnThisDevice(root: root)
        }

        func write(_ text: String, to name: String) throws { try Data(text.utf8).write(to: root.appendingPathComponent(name)) }
    }

    private final class NamesInTheCloud: Sendable {
        private let names = Mutex<Set<String>>([])
        func insert(_ name: String) { names.withLock { names in _ = names.insert(name) } }
        func contains(_ location: URL) -> Bool { names.withLock { names in names.contains(location.lastPathComponent) } }
    }

    private func makeVault(_ files: [String: String]) throws -> IndexedVault {
        let root = try TemporaryVault.make(files: files, for: self).root.resolvingSymlinksInPath()
        let names = NamesInTheCloud()
        let status = CloudFileStatus(isNotDownloaded: names.contains, isDatalessPlaceholder: names.contains, requestDownload: { _ in })
        let indexFolder = try TemporaryVault.make(prefix: "RememberedBasesIndex", for: self).root
        return IndexedVault(index: try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"), cloudFileStatus: status), root: root,
                            namesInTheCloud: names)
    }

    func testABaseTakenOffTheDeviceIsRememberedAsItIs() async throws {
        let vault = try makeVault(["Places.base": Self.firstText, "Note.md": "Text."])
        try await vault.scanAndRemember()
        vault.namesInTheCloud.insert("Places.base")
        try await vault.scanAndRemember()

        let base = try await vault.remembered("Places.base")
        let note = try await vault.remembered("Note.md")

        XCTAssertEqual(base, RememberedBase(text: Self.firstText, isCurrent: true))
        XCTAssertNil(note, "Only bases are kept.")
    }

    func testABaseChangedWhileInTheCloudIsRememberedAsItWas() async throws {
        let vault = try makeVault(["Places.base": Self.firstText])
        try await vault.scanAndRemember()
        vault.namesInTheCloud.insert("Places.base")
        try vault.write(Self.secondText, to: "Places.base")
        try await vault.scanAndRemember()

        let base = try await vault.remembered("Places.base")

        XCTAssertEqual(base, RememberedBase(text: Self.firstText, isCurrent: false), "What is in the cloud was not read.")
    }

    func testABaseChangedOnThisDeviceIsReadAgainAndADeletedOneForgotten() async throws {
        let vault = try makeVault(["Places.base": Self.firstText, "Old.base": Self.firstText])
        try await vault.scanAndRemember()
        try vault.write(Self.secondText, to: "Places.base")
        try FileManager.default.removeItem(at: vault.root.appendingPathComponent("Old.base"))
        try await vault.scanAndRemember()

        let changedBase = try await vault.remembered("Places.base")
        let deletedBase = try await vault.remembered("Old.base")

        XCTAssertEqual(changedBase, RememberedBase(text: Self.secondText, isCurrent: true))
        XCTAssertNil(deletedBase)
    }

    func testAnEmptiedIndexRemembersNoBase() async throws {
        let vault = try makeVault(["Places.base": Self.firstText])
        try await vault.scanAndRemember()
        try await vault.index.removeAllEntries()

        let base = try await vault.remembered("Places.base")

        XCTAssertNil(base)
    }
}
