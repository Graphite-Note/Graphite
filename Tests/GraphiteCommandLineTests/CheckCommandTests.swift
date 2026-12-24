/**
 * File: CheckCommandTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: graphite check on made-up vaults: each rule, the exit codes, the JSON, baselines, and files that are in
 *              the cloud or refused.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteTestSupport
import XCTest
@testable import GraphiteCommandLine

final class CheckCommandTests: XCTestCase {
    private struct ReportedFinding: Decodable, Equatable {
        let path: String
        let rule: String
        let severity: String
        let subject: String
        let line: Int?
        let column: Int?
        let novelty: String?
    }

    private struct Report: Decodable {
        let schemaVersion: Int
        let checkedFileCount: Int
        let errorCount: Int
        let findings: [ReportedFinding]
    }

    private func makeVault(_ files: [String: String]) throws -> TemporaryVault {
        try TemporaryVault.make(files: files.merging([".obsidian/app.json": "{}"]) { file, _ in file }, for: self)
    }

    private func run(_ arguments: [String], in vault: TemporaryVault, access: VaultFileAccess = VaultFileAccess()) async -> CommandLineTool.Result {
        await CommandLineTool(currentDirectory: vault.root, cache: CommandCache(directory: vault.location(of: ".cache")), access: access).run(arguments)
    }

    private func report(_ arguments: [String], in vault: TemporaryVault, access: VaultFileAccess = VaultFileAccess()) async throws -> Report {
        let result = await run(["check", "--json"] + arguments, in: vault, access: access)
        XCTAssertEqual(result.errorOutput, "")
        return try JSONDecoder().decode(Report.self, from: Data(result.output.utf8))
    }

    /// The rule and subject of each finding, which most tests are about.
    private func problems(_ arguments: [String], in vault: TemporaryVault, access: VaultFileAccess = VaultFileAccess()) async throws -> [String] {
        try await report(arguments, in: vault, access: access).findings.map { finding in finding.rule + " " + finding.subject }
    }

    // MARK: Links

    func testLinksThatAreAnsweredGiveNothing() async throws {
        let vault = try makeVault([
            "Course/Lecture 1.md": "# Intro\n\n## Part\n\nA block. ^one\n\nA claim.[^n]\n\n[^n]: Source.\n",
            "Course/Picture.png": "", "Home.md": """
            [[Lecture 1]] [[Course/Lecture 1|shown]] [[lecture 1#Intro]] [[Lecture 1#Intro#Part]] [[Lecture 1#^one]] ![[Picture.png|100]]
            [text](Course/Lecture%201.md#Part) [[#Own]] [web](https://example.com) [mail](mailto:a@example.com) `[[code]]`

            # Own
            """
        ])
        let result = await run(["check", "."], in: vault)
        XCTAssertEqual(result, CommandLineTool.Result(output: "2 files checked: 0 errors, 0 warnings, 0 for information.\n", exitCode: .success))
    }

    func testUnansweredLinksAreErrorsWithTheirPlace() async throws {
        let vault = try makeVault(["Home.md": "First\r\n\r\n🙂 [[Missing|shown]] and ![[Gone.png]]\n[x](No%20file.md)\n"])
        let report = try await report(["Home.md"], in: vault)
        XCTAssertEqual(report.schemaVersion, 1)
        XCTAssertEqual(report.errorCount, 3)
        XCTAssertEqual(report.findings, [
            ReportedFinding(path: "Home.md", rule: "unresolved-link", severity: "error", subject: "Missing", line: 3, column: 4, novelty: nil),
            ReportedFinding(path: "Home.md", rule: "unresolved-embed", severity: "error", subject: "Gone.png", line: 3, column: 26, novelty: nil),
            ReportedFinding(path: "Home.md", rule: "unresolved-link", severity: "error", subject: "No file.md", line: 4, column: 1, novelty: nil)
        ])
    }

    func testAReferenceIsReportedWhereItIsUsedAndAFootnoteIsNoLink() async throws {
        let vault = try makeVault(["Home.md": "A [text][lost] and a claim.[^n]\n\n[lost]: gone.md\n[^n]: Source.\n"])
        let findings = try await report(["."], in: vault).findings
        XCTAssertEqual(findings.map { finding in "\(finding.subject) \(finding.line ?? 0)" }, ["gone.md 1"])
    }

    func testBracketsInAFormulaAreNoLink() async throws {
        let vault = try makeVault(["Home.md": "$A[[1]]$ and [[Lost]] for $5.\n\n$$\nB[[2]]\n$$\n\n`$` [[Gone]] $x$\n"])
        let found = try await problems(["."], in: vault)
        XCTAssertEqual(found, ["unresolved-link Lost", "unresolved-link Gone"])
    }

    /// Obsidian takes a property for a link only when the link is all of its quoted value.
    func testLinksInProperties() async throws {
        let vault = try makeVault(["Home.md": """
            ---
            up: "[[Lost]]"
            related:
              - '[[Gone|shown]]'
              - "[text](Away.md)"
            list: [[Unquoted]]
            about: "see [[Inside]] there"
            ---

            """])
        let found = try await problems(["."], in: vault)
        XCTAssertEqual(found, ["unresolved-link Lost", "unresolved-link Gone", "unresolved-link Away.md"])
    }

    func testMissingHeadingsBlocksAndFootnotes() async throws {
        let vault = try makeVault([
            "Note.md": "# One\n\n## Two\n\nText ^kept\n",
            "Home.md": "[[Note#Three]]\n\n[[Note#Two#One]]\n\n[[Note#^lost]]\n\n[[Note#[^1]]]\n\n[x](Note.md#No%20heading)\n"
        ])
        let found = try await problems(["Home.md"], in: vault)
        XCTAssertEqual(found, ["missing-heading Note.md#Three", "missing-heading Note.md#Two#One", "missing-block Note.md#^lost",
                               "missing-heading Note.md#[^1", "missing-heading Note.md#No heading"])
    }

    // MARK: Properties, bases, canvases

    func testFrontmatterThatIsNotYAML() async throws {
        let vault = try makeVault(["Broken.md": "---\ntitle: a\ntags: [one, two\n---\nText\n", "List.md": "---\n- one\n---\n", "Empty.md": "---\n---\n",
                                   "Twice.md": "---\nkey: 1\nkey: 2\n---\n"])
        let findings = try await report(["."], in: vault).findings
        XCTAssertEqual(findings.map(\.path), ["Broken.md", "List.md", "Twice.md"])
        XCTAssertEqual(Set(findings.map(\.rule)), ["invalid-frontmatter"])
    }

    func testPropertyValuesAgainstTheirTypes() async throws {
        let vault = try makeVault([
            ".obsidian/types.json": #"{"types": {"due": "date", "count": "number", "done": "checkbox", "topic": "text", "links": "multitext"}}"#,
            "Good.md": "---\ndue: 2026-12-22\ncount: 3\ndone: false\ntopic: x\nlinks: [a, b]\nother: [1, 2]\ntags: [a]\n---\n",
            "Empty.md": "---\ndue:\ncount:\ndone:\ntopic:\nlinks:\n---\n",
            "Bad.md": "---\ndue: soon\ncount: many\nDone: maybe\ntopic: 5\nlinks: 4\n---\n"
        ])
        let report = try await report(["."], in: vault)
        XCTAssertEqual(report.errorCount, 0)
        XCTAssertEqual(report.findings.map { finding in "\(finding.path) \(finding.subject) \(finding.line ?? 0) \(finding.severity)" },
                       ["Bad.md due 2 warning", "Bad.md count 3 warning", "Bad.md Done 4 warning", "Bad.md topic 5 warning", "Bad.md links 6 warning"])
        let exitCode = await run(["check", "Bad.md"], in: vault).exitCode
        XCTAssertEqual(exitCode, .success, "A warning does not fail a check.")
    }

    func testBasesAndCanvasesThatCannotBeRead() async throws {
        let vault = try makeVault([
            "Good.base": "views:\n  - type: table\n    name: All\n", "Bad.base": "views: [\n", "Part.base": "views: 5\n", "Note.md": "# A\n",
            "Good.canvas": #"{"nodes":[{"id":"1","type":"file","file":"Note.md","x":0,"y":0,"width":1,"height":1}],"edges":[]}"#,
            "Bad.canvas": "{\n\"nodes\": [,]}",
            "Links.canvas": """
            {"nodes":[{"id":"1","type":"file","file":"Lost one.md","x":0,"y":0,"width":1,"height":1},
            {"id":"2","type":"text","text":"[[Note#B]]","x":0,"y":0,"width":1,"height":1}],"edges":[]}
            """
        ])
        let findings = try await report(["."], in: vault).findings
        XCTAssertEqual(findings.map { finding in "\(finding.path) \(finding.rule) \(finding.subject)" }, [
            "Bad.base invalid-base ", "Bad.canvas invalid-canvas ", "Links.canvas missing-heading Note.md#B", "Links.canvas unresolved-embed Lost one.md",
            "Part.base incomplete-base “views” must be a list."
        ])
        XCTAssertEqual(Set(findings.map(\.severity)), ["error"])
        XCTAssertEqual(findings.first { finding in finding.path == "Bad.canvas" }?.line, 2)
    }

    // MARK: Baselines

    func testOnlyProblemsAnEditIntroducedCount() async throws {
        let vault = try makeVault(["Home.md": "[[Old]]\n"])
        let baseline = vault.root.appending(path: ".baseline").path
        let saved = await run(["check", "--save-baseline", baseline, "Home.md"], in: vault)
        XCTAssertEqual(saved, CommandLineTool.Result(exitCode: .success))

        try vault.writeFile("Home.md", text: "A new line\n\n[[Old]]\n")
        let unchanged = await run(["check", "--baseline", baseline, "Home.md"], in: vault)
        XCTAssertEqual(unchanged.exitCode, .success)
        XCTAssertEqual(unchanged.output, "1 file checked: 0 errors, 0 warnings, 0 for information. 1 more were there before the edit.\n")

        try vault.writeFile("Home.md", text: "[[Old]] [[Old]] [[New]]\n")
        // A second snapshot does not turn the edit's problems into old ones.
        _ = await run(["check", "--save-baseline", baseline, "Home.md"], in: vault)
        let findings = try await report(["--baseline", baseline, "Home.md"], in: vault).findings
        XCTAssertEqual(findings.map { finding in "\(finding.subject) \(finding.novelty ?? "")" }, ["Old known", "Old new", "New new"])
        let edited = await run(["check", "--baseline", baseline, "Home.md"], in: vault)
        XCTAssertEqual(edited.exitCode, .problemsFound)
    }

    func testAFileMadeByTheEditHasOnlyNewProblems() async throws {
        let vault = try makeVault([:])
        let baseline = vault.root.appending(path: ".baseline").path
        let saved = await run(["check", "--save-baseline", baseline, "Made.md"], in: vault)
        XCTAssertEqual(saved.exitCode, .success)
        try vault.writeFile("Made.md", text: "[[Lost]]")
        let result = await run(["check", "--baseline", baseline, "Made.md"], in: vault)
        XCTAssertEqual(result.exitCode, .problemsFound)
    }

    func testAFileWithoutABaselineIsNamedAndDoesNotFail() async throws {
        let vault = try makeVault(["Home.md": "[[Lost]]"])
        let result = await run(["check", "--baseline", vault.root.appending(path: ".baseline").path, "Home.md"], in: vault)
        XCTAssertEqual(result.exitCode, .success)
        XCTAssertTrue(result.output.contains("1 more are in files without a baseline"), result.output)
    }

    func testABaselineHoldsNoTextOfTheNote() async throws {
        let vault = try makeVault(["Home.md": "A confidential sentence. [[Lost]]"])
        let folder = vault.root.appending(path: ".baseline")
        _ = await run(["check", "--save-baseline", folder.path, "Home.md"], in: vault)
        let records = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let text = try String(contentsOf: XCTUnwrap(records.first), encoding: .utf8)
        XCTAssertFalse(text.contains("confidential"), text)
        XCTAssertTrue(text.contains("Lost"))
    }

    // MARK: Files that cannot be read

    func testFilesOnlyInTheCloudNeverFail() async throws {
        let vault = try makeVault(["Cloud.md": "# A\n", "Home.md": "[[Cloud]] [[Cloud#Missing]]", "Far/Inside.md": "", "Links.md": "[[Inside]]"])
        let access = VaultFileAccess { path, _ in path.hasSuffix("/Cloud.md") || path.hasSuffix("/Far") }
        let found = try await problems(["."], in: vault, access: access)
        XCTAssertEqual(found, ["unverified-file ", "unverified-target Cloud#Missing", "unverified-target Inside", "unverified-file "])
        let result = await run(["check", "."], in: vault, access: access)
        XCTAssertEqual(result.exitCode, .success)
    }

    func testAFileTheSystemRefusesIsAnErrorAndATargetAWarning() async throws {
        let vault = try makeVault(["Locked.md": "# A\n", "Home.md": "[[Locked#A]]"])
        let location = vault.location(of: "Locked.md")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: location.path)
        addTeardownBlock { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: location.path) }
        let report = try await report(["."], in: vault)
        XCTAssertEqual(report.findings.map { finding in "\(finding.path) \(finding.rule) \(finding.severity)" },
                       ["Home.md unreadable-target warning", "Locked.md unreadable-file error"])
    }

    func testAVaultTheSystemRefusesFailsWithWhatToDo() async throws {
        let vault = try makeVault(["Home.md": ""])
        try FileManager.default.setAttributes([.posixPermissions: 0o100], ofItemAtPath: vault.root.path)
        let root = vault.root
        addTeardownBlock { try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path) }
        let result = await run(["check", "Home.md"], in: vault)
        XCTAssertEqual(result.exitCode, .failure)
        XCTAssertTrue(result.errorOutput.contains("macOS refused access"), result.errorOutput)
    }

    func testAnAccessThatNeverAnswersIsGivenUpOn() async throws {
        let vault = try makeVault(["Home.md": ""])
        let neverAnswered = DispatchSemaphore(value: 0)
        defer { neverAnswered.signal() }
        let access = VaultFileAccess { _, _ in neverAnswered.wait(); neverAnswered.signal(); return false }
        let result = await CommandLineTool(currentDirectory: vault.root, cache: CommandCache(directory: vault.location(of: ".cache")), access: access, accessDeadline: {}).run(["check", "Home.md"])
        XCTAssertEqual(result.exitCode, .failure)
        XCTAssertTrue(result.errorOutput.contains("macOS gave no answer"), result.errorOutput)
    }

    // MARK: Which files

    func testWrongArguments() async throws {
        let vault = try makeVault(["Home.md": ""])
        for arguments in [[], ["nonsense"], ["check"], ["check", "--unknown", "Home.md"], ["check", "--vault"], ["check", "Lost.md"],
                          ["check", "--baseline", "a", "--save-baseline", "b", "Home.md"]] {
            let result = await run(arguments, in: vault)
            XCTAssertEqual(result.exitCode, .failure, "\(arguments)")
            XCTAssertFalse(result.errorOutput.isEmpty, "\(arguments)")
        }
    }

    func testFilesOutsideAVault() async throws {
        let folder = try TemporaryVault.make(files: ["Home.md": "[[Lost]]"], for: self)
        let refused = await run(["check", "Home.md"], in: folder)
        XCTAssertEqual(refused.exitCode, .failure)
        let skipped = await run(["check", "--skip-outside-vault", "Home.md"], in: folder)
        XCTAssertEqual(skipped, CommandLineTool.Result(exitCode: .success))
        let named = await run(["check", "--vault", ".", "Home.md"], in: folder)
        XCTAssertEqual(named.exitCode, .problemsFound)
    }

    func testHiddenFilesAreNoPartOfTheVault() async throws {
        let vault = try makeVault([".trash/Old.md": "[[Lost]]", "Home.md": "[[Old]]"])
        let everything = try await problems(["."], in: vault)
        XCTAssertEqual(everything, ["unresolved-link Old"])
        let hidden = try await problems([".trash/Old.md"], in: vault)
        XCTAssertEqual(hidden, [])
    }

    func testALinkedFolderIsFollowedOnceAndNotIntoItself() async throws {
        let vault = try makeVault(["Folder/Note.md": "", "Home.md": "[[Shared]] [[Note]]"])
        let shared = try TemporaryVault.make(files: ["Shared.md": ""], for: self)
        try FileManager.default.createSymbolicLink(at: vault.location(of: "Outside"), withDestinationURL: shared.root)
        try FileManager.default.createSymbolicLink(at: vault.location(of: "Folder/Loop"), withDestinationURL: vault.root)
        let found = try await problems(["Home.md"], in: vault)
        XCTAssertEqual(found, [])
    }

    func testADrawingWithoutEditingDataIsInformation() async throws {
        let vault = try makeVault([:])
        // The smallest picture: one transparent pixel.
        let picture = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJ"
            + "AAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="))
        try vault.writeFile("Drawing 2026-12-22 10.00.00.png", data: picture)
        try vault.writeFile("Photo.png", data: picture)
        let report = try await report(["."], in: vault)
        XCTAssertEqual(report.findings.map { finding in "\(finding.path) \(finding.rule) \(finding.severity)" },
                       ["Drawing 2026-12-22 10.00.00.png drawing-without-editing-data information"])
        XCTAssertEqual(report.errorCount, 0)
    }
}
