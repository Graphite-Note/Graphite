/**
 * File: FilesThatCannotBeOpenedTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A note in UTF-16, or a named pipe called like one, does not open, is left as it is, and the tab says why.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Darwin
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class FilesThatCannotBeOpenedTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    /// “This note is not UTF-8 encoded” sounded as if a note from Windows' Notepad were damaged. Written without its mark, it
    /// opened with a zero after every letter, and what was typed there went between them as UTF-8.
    func testANoteInUTF16IsRefusedInWordsThatSaySo() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Other.md": "Text\n"])
        let text = "Notes of a lecture\r\n"
        let withoutMark = try XCTUnwrap(text.data(using: .utf16LittleEndian))
        for (name, contents) in ["Marked.md": Data([0xFF, 0xFE]) + withoutMark, "Unmarked.md": withoutMark] {
            try contents.write(to: vault.appendingPathComponent(name))
            await workspace.open(try VaultPath(name))
            XCTAssertNil(workspace.openMarkdownSession(at: try VaultPath(name)), name)
            XCTAssertEqual(workspace.activeDocument.loadFailure?.message, "This note is text in UTF-16, and Graphite reads only UTF-8.", name)
            XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent(name)), contents, name)
        }
    }

    /// Reading a pipe waits until something writes into it: the tab stayed empty, and quitting waited too.
    func testANamedPipeIsRefusedAtOnce() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Other.md": "Text\n"])
        XCTAssertEqual(mkfifo(vault.appendingPathComponent("Pipe.md").path, 0o644), 0)

        await workspace.open(try VaultPath("Pipe.md"))

        XCTAssertNil(workspace.openMarkdownSession(at: try VaultPath("Pipe.md")))
        XCTAssertTrue(workspace.activeDocument.loadFailure?.message.contains("a named pipe") == true, workspace.activeDocument.loadFailure?.message ?? "no message")
    }
}
