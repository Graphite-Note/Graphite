/**
 * File: WriteCommandTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: graphite move, attach and pdf on made-up vaults: what they change, what a dry run leaves alone, and when
 *              they refuse.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CoreGraphics
import Foundation
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
import PDFKit
import XCTest
@testable import GraphiteCommandLine

final class WriteCommandTests: XCTestCase {
    private func makeVault(_ files: [String: String]) throws -> TemporaryVault {
        try TemporaryVault.make(files: files.merging([".obsidian/app.json": "{}"]) { file, _ in file }, for: self)
    }

    private func run(_ arguments: [String], in vault: TemporaryVault, access: VaultFileAccess = VaultFileAccess()) async -> CommandLineTool.Result {
        await CommandLineTool(currentDirectory: vault.root, cache: CommandCache(directory: vault.location(of: ".cache")), access: access).run(arguments)
    }

    private func text(_ path: String, in vault: TemporaryVault) throws -> String { try String(contentsOf: vault.location(of: path), encoding: .utf8) }

    private func exists(_ path: String, in vault: TemporaryVault) -> Bool { FileManager.default.fileExists(atPath: vault.location(of: path).path) }

    private func hash(_ path: String, in vault: TemporaryVault) throws -> String { try FileRevision.read(vault.location(of: path)).digest }

    // MARK: move

    func testMoveRewritesTheLinks() async throws {
        let vault = try makeVault(["Old.md": "# Part\n",
                                   "Home.md": "[[Old#Part|shown]] and [text](Old.md)\n", "Folder/Deep.md": "![[Old]]\n", "Other.md": "Old\n"])
        let result = await run(["move", "Old.md", "Folder/New.md"], in: vault)
        XCTAssertEqual(result.errorOutput, "")
        XCTAssertEqual(result.exitCode, .success)
        XCTAssertFalse(exists("Old.md", in: vault))
        XCTAssertEqual(try text("Folder/New.md", in: vault), "# Part\n")
        XCTAssertEqual(try text("Other.md", in: vault), "Old\n")
        let check = await run(["check", "."], in: vault)
        XCTAssertEqual(check.exitCode, .success, check.output)
        XCTAssertTrue(try text("Home.md", in: vault).contains("New#Part|shown"))
    }

    /// The shell's folder, the vault and the new name may each be written through another link to the same place.
    func testMoveInAVaultReachedThroughALinkedFolder() async throws {
        let vault = try makeVault(["Old.md": "", "Home.md": "[[Old]]\n"]), other = try makeVault([:])
        let link = other.location(of: "Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: vault.root)
        let result = await run(["move", "--vault", link.path, "Old.md", "New.md"], in: vault)
        XCTAssertEqual(result.exitCode, .success, result.errorOutput)
        XCTAssertEqual(try text("Home.md", in: vault), "[[New]]\n")
        let realPath = vault.root.resolvingSymlinksInPath().path
        let privateFolder = URL(filePath: realPath.hasPrefix("/private/") ? realPath : "/private" + realPath, directoryHint: .isDirectory)
        let back = await CommandLineTool(currentDirectory: privateFolder, cache: CommandCache(directory: vault.location(of: ".cache")))
            .run(["move", "New.md", "Old.md"])
        XCTAssertEqual(back.exitCode, .success, back.errorOutput)
        XCTAssertTrue(exists("Old.md", in: vault))
    }

    func testADryRunOfAMoveChangesNothing() async throws {
        let vault = try makeVault(["Old.md": "", "Home.md": "[[Old]]"])
        let result = await run(["move", "--dry-run", "Old.md", "New.md"], in: vault)
        XCTAssertEqual(result, CommandLineTool.Result(output: "Would move Old.md to New.md.\nWould update Home.md: 1 link.\n", exitCode: .success))
        XCTAssertTrue(exists("Old.md", in: vault))
        XCTAssertEqual(try text("Home.md", in: vault), "[[Old]]")
    }

    func testMovingAFolderMovesItsFiles() async throws {
        let vault = try makeVault(["Course/One.md": "[[Two]]", "Course/Two.md": "", "Home.md": "[[Course/One]]"])
        let result = await run(["move", "Course", "Archive/Course"], in: vault)
        XCTAssertEqual(result.exitCode, .success, result.errorOutput)
        XCTAssertTrue(exists("Archive/Course/Two.md", in: vault))
        let check = await run(["check", "."], in: vault)
        XCTAssertEqual(check.exitCode, .success, check.output)
    }

    func testMoveRefusesWhileANoteCannotBeChecked() async throws {
        let vault = try makeVault(["Old.md": "", "Home.md": "[[Old]]", "Locked.md": "[[Old]]"])
        let location = vault.location(of: "Locked.md")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: location.path)
        addTeardownBlock { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: location.path) }
        let refused = await run(["move", "Old.md", "New.md"], in: vault)
        XCTAssertEqual(refused.exitCode, .failure)
        XCTAssertTrue(refused.errorOutput.contains("Locked.md"), refused.errorOutput)
        XCTAssertTrue(exists("Old.md", in: vault))
        XCTAssertEqual(try text("Home.md", in: vault), "[[Old]]")

        let allowed = await run(["move", "--allow-incomplete", "Old.md", "New.md"], in: vault)
        XCTAssertEqual(allowed.exitCode, .problemsFound)
        XCTAssertTrue(allowed.output.contains("Locked.md"), allowed.output)
        XCTAssertEqual(try text("Home.md", in: vault), "[[New]]")
    }

    /// The index does not look into a linked folder, whose notes Obsidian shows as part of the vault.
    func testMoveRefusesWhileANoteInALinkedFolderMayLink() async throws {
        let vault = try makeVault(["Old name.md": "", "Free.md": ""])
        let outside = try makeVault(["Linked.md": "[there](Old%20name.md)", "Unrelated.md": "Text"])
        try FileManager.default.createSymbolicLink(at: vault.location(of: "Shared"), withDestinationURL: outside.root)
        let refused = await run(["move", "Old name.md", "New.md"], in: vault)
        XCTAssertEqual(refused.exitCode, .failure)
        XCTAssertTrue(refused.errorOutput.contains("Shared/Linked.md"), refused.errorOutput)
        XCTAssertFalse(refused.errorOutput.contains("Unrelated.md"), refused.errorOutput)
        XCTAssertTrue(exists("Old name.md", in: vault))
        let unlinked = await run(["move", "Free.md", "Renamed.md"], in: vault)
        XCTAssertEqual(unlinked.exitCode, .success, unlinked.errorOutput)
    }

    func testMoveRefusesWhatWouldGoWrong() async throws {
        let vault = try makeVault(["Old.md": "", "Taken.md": "kept", "Folder/In.md": ""])
        for arguments in [["Old.md"], ["Old.md", "Taken.md"], ["Lost.md", "New.md"], ["Old.md", "Folder"], ["Old.md", "New.txt"], ["Old.md", "../New.md"],
                          ["Old.md", "A|b.md"], ["Folder", "Folder/Inner"], ["Old.md", "New.md", "--expect-hash", String(repeating: "0", count: 64)],
                          ["Old.md", "New.md", "--expect-hash", "short"]] {
            let result = await run(["move"] + arguments, in: vault)
            XCTAssertEqual(result.exitCode, .failure, "\(arguments)")
            XCTAssertFalse(result.errorOutput.isEmpty)
        }
        XCTAssertTrue(exists("Old.md", in: vault))
        XCTAssertEqual(try text("Taken.md", in: vault), "kept")
        let currentHash = try hash("Old.md", in: vault)
        let result = await run(["move", "Old.md", "New.md", "--expect-hash", currentHash], in: vault)
        XCTAssertEqual(result.exitCode, .success, result.errorOutput)
    }

    // MARK: attach

    func testAttachFollowsTheVaultsSettings() async throws {
        let vault = try makeVault([".obsidian/app.json": #"{"attachmentFolderPath": "./files"}"#, "Course/Note.md": "Text", "Course/files/Plot.png": "other"])
        let source = try TemporaryVault.make(files: ["Plot.png": "picture"], for: self).location(of: "Plot.png").path
        let planned = await run(["attach", "--dry-run", source, "--to", "Course/Note.md"], in: vault)
        XCTAssertEqual(planned.exitCode, .success, planned.errorOutput)
        XCTAssertFalse(exists("Course/files/Plot 1.png", in: vault))
        let result = await run(["attach", source, "--to", "Course/Note.md"], in: vault)
        XCTAssertEqual(result.exitCode, .success, result.errorOutput)
        XCTAssertEqual(try text("Course/files/Plot 1.png", in: vault), "picture")
        XCTAssertEqual(try text("Course/files/Plot.png", in: vault), "other")
        XCTAssertEqual(try text("Course/Note.md", in: vault), "Text\n![[Plot 1.png]]\n")
    }

    /// `![[Photo.png]]` in a note moved away from its picture went over to a new file of the name beside the note.
    func testAttachTakesNoNameAnotherFolderHas() async throws {
        let vault = try makeVault([
            ".obsidian/app.json": #"{"attachmentFolderPath": "./Pictures"}"#, "Archive/Lecture.md": "![[Photo.png]]\n",
            "Course/Pictures/photo.PNG": "first", "Other/Photo 1.png": "another"
        ])
        let source = try TemporaryVault.make(files: ["Photo.png": "second"], for: self).location(of: "Photo.png").path
        let result = await run(["attach", source, "--to", "Archive/Lecture.md"], in: vault)
        XCTAssertEqual(result.exitCode, .success, result.errorOutput)
        XCTAssertEqual(try text("Archive/Pictures/Photo 2.png", in: vault), "second")
        XCTAssertEqual(try text("Archive/Lecture.md", in: vault), "![[Photo.png]]\n![[Photo 2.png]]\n")
    }

    func testAttachWritesMarkdownLinksWhenTheVaultDoes() async throws {
        let vault = try makeVault([
            ".obsidian/app.json": #"{"useMarkdownLinks": true, "newLinkFormat": "absolute", "attachmentFolderPath": "My files"}"#, "Note.md": "a\nb\n"
        ])
        let source = try TemporaryVault.make(files: ["x.png": "picture"], for: self).location(of: "x.png").path
        let result = await run(["attach", source, "--to", "Note.md", "--name", "New plot", "--line", "2"], in: vault)
        XCTAssertEqual(result.exitCode, .success, result.errorOutput)
        XCTAssertEqual(try text("Note.md", in: vault), "a\n![](My%20files/New%20plot.png)\nb\n")
        let check = await run(["check", "Note.md"], in: vault)
        XCTAssertEqual(check.exitCode, .success, check.output)
    }

    func testAttachRefusesAChangedNoteAndLeavesNoCopy() async throws {
        let vault = try makeVault(["Note.md": "---\na: 1\n---\nText\n"])
        let source = try TemporaryVault.make(files: ["x.png": "picture"], for: self).location(of: "x.png").path
        for arguments in [["--expect-hash", String(repeating: "0", count: 64)], ["--line", "2"], ["--line", "99"], ["--name", "a/b"]] {
            let result = await run(["attach", source, "--to", "Note.md"] + arguments, in: vault)
            XCTAssertEqual(result.exitCode, .failure, "\(arguments)")
        }
        XCTAssertFalse(exists("x.png", in: vault))
        XCTAssertEqual(try text("Note.md", in: vault), "---\na: 1\n---\nText\n")
        let copied = await run(["attach", source, "--to", "Note.md", "--no-embed"], in: vault)
        XCTAssertEqual(copied.output, "Copied the file to x.png.\nEmbed it with ![[x.png]]\n")
        XCTAssertEqual(try text("Note.md", in: vault), "---\na: 1\n---\nText\n")
    }

    // MARK: pdf

    /// A PDF whose pages are 100, 101, … points wide, so each is known again.
    private func pdf(pageCount: Int, firstWidth: Int = 100) throws -> Data {
        let data = NSMutableData()
        let context = try XCTUnwrap(CGDataConsumer(data: data).flatMap { consumer in CGContext(consumer: consumer, mediaBox: nil, nil) })
        for number in 0..<pageCount {
            var mediaBox = CGRect(x: 0, y: 0, width: firstWidth + number, height: 200)
            context.beginPage(mediaBox: &mediaBox)
            context.endPage()
        }
        context.closePDF()
        return data as Data
    }

    private func pageWidths(_ path: String, in vault: TemporaryVault) throws -> [Int] {
        let document = try XCTUnwrap(PDFDocument(url: vault.location(of: path)))
        return try (0..<document.pageCount).map { index in Int(try XCTUnwrap(document.page(at: index)).bounds(for: .mediaBox).width) }
    }

    func testPageOperations() async throws {
        for (arguments, widths) in [
            (["delete", "--pages", "1,3-4"], [101]), (["duplicate", "--pages", "1-2"], [100, 100, 101, 101, 102, 103]),
            (["move", "--page", "4", "--to", "1"], [103, 100, 101, 102]), (["insert", "--from", "Other.pdf", "--at", "5"], [100, 101, 102, 103, 300, 301])
        ] {
            let vault = try makeVault([:])
            try vault.writeFile("Notes.pdf", data: try pdf(pageCount: 4))
            try vault.writeFile("Other.pdf", data: try pdf(pageCount: 2, firstWidth: 300))
            let before = try hash("Notes.pdf", in: vault)
            let planned = await run(["pdf"] + arguments + ["Notes.pdf", "--dry-run"], in: vault)
            XCTAssertEqual(planned.output, "Would change Notes.pdf: 4 pages before, \(widths.count) after.\n")
            XCTAssertEqual(try hash("Notes.pdf", in: vault), before)
            let result = await run(["pdf"] + arguments + ["Notes.pdf", "--expect-hash", before], in: vault)
            XCTAssertEqual(result.exitCode, .success, "\(arguments) \(result.errorOutput)")
            XCTAssertEqual(try pageWidths("Notes.pdf", in: vault), widths, "\(arguments)")
        }
    }

    func testRotatingPages() async throws {
        let vault = try makeVault([:])
        try vault.writeFile("Notes.pdf", data: try pdf(pageCount: 2))
        let result = await run(["pdf", "rotate", "Notes.pdf", "--pages", "2", "--counterclockwise"], in: vault)
        XCTAssertEqual(result.exitCode, .success, result.errorOutput)
        let document = try XCTUnwrap(PDFDocument(url: vault.location(of: "Notes.pdf")))
        XCTAssertEqual([document.page(at: 0)?.rotation, document.page(at: 1)?.rotation], [0, 270])
    }

    func testPageOperationsThatAreRefused() async throws {
        let vault = try makeVault(["Text.pdf": "no PDF"])
        try vault.writeFile("Notes.pdf", data: try pdf(pageCount: 2))
        let before = try hash("Notes.pdf", in: vault)
        for arguments in [["delete", "Notes.pdf", "--pages", "1-2"], ["delete", "Notes.pdf"], ["delete", "Notes.pdf", "--pages", "3"],
                          ["delete", "Notes.pdf", "--pages", "0"],
                          ["delete", "Notes.pdf", "--pages", "2-1"], ["burn", "Notes.pdf"], ["insert", "Notes.pdf", "--at", "1"],
                          ["insert", "Notes.pdf", "--at", "1", "--from", "Text.pdf"],
                          ["rotate", "Text.pdf", "--pages", "1"], ["rotate", "Notes.pdf", "--pages", "1", "--expect-hash", String(repeating: "0", count: 64)]] {
            let result = await run(["pdf"] + arguments, in: vault)
            XCTAssertEqual(result.exitCode, .failure, "\(arguments)")
        }
        XCTAssertEqual(try hash("Notes.pdf", in: vault), before)
    }

    // MARK: Shared

    func testAFileOnlyInTheCloudIsNotChanged() async throws {
        let vault = try makeVault(["Note.md": "", "Home.md": "[[Note]]"])
        let access = VaultFileAccess { path, _ in path.hasSuffix("/Note.md") }
        let result = await run(["move", "Note.md", "New.md"], in: vault, access: access)
        XCTAssertEqual(result.exitCode, .failure)
        XCTAssertTrue(result.errorOutput.contains("only in iCloud"), result.errorOutput)
    }

    func testASecondCommandWaitsForTheVault() async throws {
        let vault = try makeVault(["Old.md": ""])
        let cache = CommandCache(directory: vault.location(of: ".cache"))
        let tool = CommandLineTool(currentDirectory: vault.root, cache: cache)
        // Another command's root is spelled as it was typed; the lock is the same.
        let lock = try await VaultLock.acquire(for: vault.root, tool: tool)
        let impatient = CommandLineTool(currentDirectory: vault.root, cache: cache, accessDeadline: {})
        do {
            _ = try await VaultLock.acquire(for: vault.root, tool: impatient)
            XCTFail("The vault was locked twice.")
        } catch {
            XCTAssertTrue(error.message.contains("Another graphite command"), error.message)
        }
        withExtendedLifetime(lock) {}
    }

    func testInsertingALineKeepsTheNotesLineEndings() throws {
        XCTAssertEqual(try AttachCommand.inserting("E", before: nil, in: "a\r\nb").text, "a\r\nb\r\nE\r\n")
        XCTAssertEqual(try AttachCommand.inserting("E", before: 1, in: "a\n").text, "E\na\n")
        XCTAssertEqual(try AttachCommand.inserting("E", before: nil, in: "").line, 1)
        XCTAssertEqual(try AttachCommand.inserting("E", before: nil, in: "a").line, 2)
    }
}
