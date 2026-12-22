/**
 * File: NoteShareArchiveTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The ZIP of a shared note, unpacked again: one folder named after the note with every file at its vault
 *              path, missing files left out and named, and the vault unchanged.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteApple
import GraphiteTestSupport

final class NoteShareArchiveTests: XCTestCase {
    private var vault: TemporaryVault!
    private var folder: URL!

    override func setUpWithError() throws {
        vault = try TemporaryVault.make(prefix: "NoteShareVault", for: self)
        folder = try TemporaryVault.make(prefix: "NoteShareOutput", for: self).root
    }

    private func archive(_ name: String, of files: [String]) throws -> NoteShareArchive {
        try NoteShareArchive.make(named: name, of: files.map { file in try VaultPath(file) }, in: vault.root, writingInto: folder) { _ in }
    }

    /// Every file of `folder` by its relative path, its name's bytes as they are on disk, with its contents and date.
    private func files(in folder: URL) throws -> [String: Data] {
        var contents: [String: Data] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) {
            var isDirectory: ObjCBool = false
            let location = folder.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: location.path, isDirectory: &isDirectory), !isDirectory.boolValue else { continue }
            contents[path] = try Data(contentsOf: location)
        }
        return contents
    }

    private func unpacked(_ archive: NoteShareArchive) throws -> [String: Data] {
        let destination = try TemporaryVault.make(prefix: "NoteShareUnpacked", for: self).root
        let unpackedArchive = try ZipArchiveUnpacking.unpack(archive.location, into: destination)
        XCTAssertEqual(unpackedArchive.leftOutEntries.count, 0)
        return try files(in: destination)
    }

    func testTheArchiveHoldsEachFileAtItsVaultPathInAFolderNamedAfterTheNote() throws {
        let picture = Data((0..<200_000).map { index in UInt8(truncatingIfNeeded: index &* 31) })
        try vault.writeFile("Travel/Été à Genève.md", text: "![[Pictures/lac.png]]")
        try vault.writeFile("Pictures/lac.png", data: picture)
        try vault.writeFile("Private.md", text: "Not shared")
        let vaultBefore = try files(in: vault.root)

        let archive = try archive("Été à Genève", of: ["Travel/Été à Genève.md", "Pictures/lac.png"])

        XCTAssertEqual(archive.location.lastPathComponent.precomposedStringWithCanonicalMapping, "Été à Genève.zip")
        XCTAssertEqual(archive.leftOutFiles, [])
        let shared = try unpacked(archive)
        XCTAssertEqual(shared, ["Été à Genève/Travel/Été à Genève.md": Data("![[Pictures/lac.png]]".utf8), "Été à Genève/Pictures/lac.png": picture])
        XCTAssertEqual(try files(in: vault.root), vaultBefore, "the vault is only read")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 1, "only the ZIP is left")
    }

    func testNoSystemMetadataIsPackedBesideTheFiles() throws {
        let note = try vault.writeFile("Trip.md", text: "Text")
        let attribute = Data("tag".utf8)
        let result = attribute.withUnsafeBytes { bytes in setxattr(note.path, "com.example.synthetic", bytes.baseAddress, bytes.count, 0, 0) }
        XCTAssertEqual(result, 0)
        XCTAssertEqual(Array(try unpacked(archive("Trip", of: ["Trip.md"])).keys), ["Trip/Trip.md"])
    }

    func testAFileThatCannotBeReadIsLeftOutAndNamed() throws {
        try vault.writeFile("Trip.md", text: "![[gone.png]] ![[kept.png]]")
        try vault.writeFile("kept.png", text: "picture")
        let archive = try archive("Trip", of: ["Trip.md", "gone.png", "kept.png"])
        XCTAssertEqual(archive.leftOutFiles.map(\.rawValue), ["gone.png"])
        XCTAssertEqual(Set(try unpacked(archive).keys), ["Trip/Trip.md", "Trip/kept.png"])
    }

    func testADeviceWithoutRoomLeftFailsTheWholeInsteadOfNamingAFileAsMissing() throws {
        let files = try ["Trip.md", "gone.png", "large.mov", "small.png"].map { file in try VaultPath(file) }
        // The two ways a full disk is reported: by Foundation's copy, and by the folders Graphite makes for the copies.
        for failure in [CocoaError(.fileWriteOutOfSpace), POSIXError(.ENOSPC)] as [any Error] {
            var copiedFiles: [String] = []
            XCTAssertThrowsError(try NoteShareArchive.copyEach(of: files, reportProgress: { _ in }, copy: { file in
                if file.rawValue == "gone.png" { throw CocoaError(.fileReadNoSuchFile) }
                if file.rawValue == "large.mov" { throw failure }
                copiedFiles.append(file.rawValue)
            })) { error in
                XCTAssertTrue(NoteShareArchive.isOutOfSpace(error), "\(error)")
            }
            XCTAssertEqual(copiedFiles, ["Trip.md"], "nothing more is copied")
        }
        XCTAssertFalse(NoteShareArchive.isOutOfSpace(CocoaError(.fileReadNoSuchFile)))
    }

    func testAFileOutsideTheVaultBehindALinkIsLeftOut() throws {
        let outside = try TemporaryVault.make(prefix: "NoteShareOutside", for: self)
        try outside.writeFile("secret.txt", text: "secret")
        try vault.writeFile("Trip.md", text: "![[secret.txt]]")
        try FileManager.default.createSymbolicLink(at: vault.location(of: "secret.txt"), withDestinationURL: outside.location(of: "secret.txt"))
        let archive = try archive("Trip", of: ["Trip.md", "secret.txt"])
        XCTAssertEqual(archive.leftOutFiles.map(\.rawValue), ["secret.txt"])
    }

    func testAMissingNoteMakesNoArchive() throws {
        XCTAssertThrowsError(try archive("Trip", of: ["Trip.md"]))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }

    func testACancelledTaskStopsBeforePacking() async throws {
        try vault.writeFile("Trip.md", text: "Text")
        let root = vault.root, folder = folder!
        let sharing = Task.detached {
            withUnsafeCurrentTask { task in task?.cancel() }
            return try NoteShareArchive.make(named: "Trip", of: [VaultPath("Trip.md")], in: root, writingInto: folder) { _ in }
        }
        do {
            _ = try await sharing.value
            XCTFail("A cancelled share makes nothing.")
        } catch is CancellationError {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }
}
