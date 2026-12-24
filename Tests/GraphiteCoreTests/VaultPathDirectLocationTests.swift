/**
 * File: VaultPathDirectLocationTests.swift
 * ----------------------------------------
 * Layer: Core tests
 * Description: The direct way to a vault path's location answers exactly as the walk that follows symbolic links does, and
 *              leaves every path with a link on the way to the walk.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

final class VaultPathDirectLocationTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "/")
    private var vault = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        directory = try TemporaryVault.make(prefix: "VaultPathDirectLocation", for: self).root
        vault = directory.appendingPathComponent("Mobile Documents/iCloud~md~vault/My Vault")
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
    }

    private static let fileNames = [
        "Note.md", "Courses/Signals & Systems/Lectures/Week 1.md", "É/Übung ñ.md", "100% #hash?query;a=b.md", "a:b.md", "back\\slash.md",
        "emoji 👩‍🚀/日本語.md", "한글/각.md", "Folder/\u{301}note.md", "dots..md", "…", "trailing .md", "%41.md", "~tilde.md", "[x](y).md", ".obsidian/app.json",
    ]

    private func makeFiles() throws {
        for name in Self.fileNames {
            // Written by hand, as the names may start with a combining mark.
            let location = URL(fileURLWithPath: vault.path + "/" + name)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(name.utf8).write(to: location)
        }
    }

    /// The vault's folder as each caller may give it: as it was made, through a symbolic link, with steps back, and missing.
    private func roots() throws -> [URL] {
        let link = directory.appendingPathComponent("Link to the vault")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: vault)
        return [vault, link, vault.resolvingSymlinksInPath(), URL(fileURLWithPath: vault.path + "/../My Vault/./"), directory.appendingPathComponent("No vault")]
    }

    func testTheDirectLocationIsTheWalkedOne() throws {
        try makeFiles()
        let otherPaths = ["Courses", "Courses/Signals & Systems", "missing.md", "missing/deeper/note.md", "courses/signals & systems", "é"]
        for root in try roots() {
            let base = root.standardizedFileURL.resolvingSymlinksInPath()
            for name in Self.fileNames + otherPaths {
                let path = try VaultPath(name)
                let direct = try XCTUnwrap(path.locationWithoutSymbolicLinks(inResolved: base), name)
                let walked = try path.walkedLocation(inResolved: base)
                XCTAssertEqual(direct, walked, name)
                XCTAssertEqual(direct.absoluteString, walked.absoluteString, name)
                XCTAssertEqual(try path.url(in: root), walked, name)
            }
        }
        for name in Self.fileNames {
            XCTAssertEqual(try Data(contentsOf: VaultPath(name).url(in: vault)), Data(name.utf8), "The file made under this name is read.")
        }
    }

    func testAPathWithASymbolicLinkOnTheWayIsWalked() throws {
        try makeFiles()
        let outside = directory.appendingPathComponent("Outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        for (name, destination) in [("inside", "Courses"), ("outside", outside.path), ("broken", "missing/note.md"), ("circle", "circle"), ("Courses/up", "..")] {
            try FileManager.default.createSymbolicLink(atPath: vault.path + "/" + name, withDestinationPath: destination)
        }
        let base = vault.standardizedFileURL.resolvingSymlinksInPath()
        for name in ["inside", "inside/Signals & Systems", "outside", "outside/secret.md", "broken", "circle", "circle/note.md", "Courses/up", "Courses/up/Note.md"] {
            XCTAssertNil(try VaultPath(name).locationWithoutSymbolicLinks(inResolved: base), name)
        }
        XCTAssertEqual(try VaultPath("inside/Signals & Systems").url(in: vault).lastPathComponent, "Signals & Systems")
        XCTAssertEqual(try VaultPath("inside").url(in: vault).lastPathComponent, "Courses")
        XCTAssertThrowsError(try VaultPath("outside/secret.md").url(in: vault)) { error in XCTAssertEqual(error as? GraphiteError, .outsideVault) }
    }

    func testTheVaultItselfAndWhatIsInsideAFileAreWalked() throws {
        try makeFiles()
        let base = vault.standardizedFileURL.resolvingSymlinksInPath()
        XCTAssertNil(VaultPath.root.locationWithoutSymbolicLinks(inResolved: base))
        XCTAssertEqual(try VaultPath.root.url(in: vault), base)
        let insideAFile = try VaultPath("Note.md/inside.md")
        XCTAssertNil(insideAFile.locationWithoutSymbolicLinks(inResolved: base))
        XCTAssertEqual(try insideAFile.url(in: vault), try insideAFile.walkedLocation(inResolved: base))
    }
}
