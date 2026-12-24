/**
 * File: CheckEditHookTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The Claude Code hook with the built command: what an edit introduced reaches the agent, old problems do
 *              not, and access that macOS refuses is never silent.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteFixtures
import GraphiteTestSupport
import XCTest

final class CheckEditHookTests: XCTestCase {
    private struct Outcome {
        let exitCode: Int32
        let output: String
        let errorOutput: String
    }

    private var temporaryFolder: TemporaryVault!

    override func setUpWithError() throws { temporaryFolder = try TemporaryVault.make(prefix: "Hook", for: self) }

    private func makeVault(_ files: [String: String]) throws -> TemporaryVault {
        try TemporaryVault.make(files: files.merging([".obsidian/app.json": "{}"]) { file, _ in file }, for: self)
    }

    /// Runs the hook as Claude Code does, optionally where the system refuses to read a folder.
    private func runHook(_ moment: String, file: URL, refusing refusedFolder: URL? = nil, command: String? = nil) throws -> Outcome {
        let script = FixtureFolders.repositoryRoot.appendingPathComponent("AgentSkills/graphite-vault/scripts/check-edit-hook.sh")
        let products = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let process = Process()
        if let refusedFolder {
            // The sandbox answers as macOS does for a folder whose privacy prompt was declined: "Operation not permitted".
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
            let refusedPath = refusedFolder.resolvingSymlinksInPath().path
            process.arguments = ["-p", "(version 1)(allow default)(deny file-read-data (subpath \"/private\(refusedPath)\") (subpath \"\(refusedPath)\"))",
                                 "/bin/sh", script.path, moment]
        } else {
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [script.path, moment]
        }
        process.environment = ["PATH": "/usr/bin:/bin", "TMPDIR": temporaryFolder.root.path,
                               "GRAPHITE_COMMAND": command ?? products.appendingPathComponent("graphite").path]
        let input = Pipe(), output = Pipe(), errorOutput = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errorOutput
        try process.run()
        let event: [String: Any] = ["session_id": "a/session", "tool_input": ["file_path": file.path]]
        input.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject: event))
        try input.fileHandleForWriting.close()
        let outputText = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let errorText = String(decoding: errorOutput.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return Outcome(exitCode: process.terminationStatus, output: outputText, errorOutput: errorText)
    }

    func testOnlyWhatTheEditIntroducedReachesTheAgent() throws {
        let vault = try makeVault(["Home.md": "[[Old]]"])
        let file = vault.location(of: "Home.md")
        XCTAssertEqual(try runHook("before", file: file).exitCode, 0)
        try vault.writeFile("Home.md", text: "Better\n\n[[Old]]")
        let harmless = try runHook("after", file: file)
        XCTAssertEqual(harmless.exitCode, 0, harmless.errorOutput)
        XCTAssertEqual(harmless.output, "")

        XCTAssertEqual(try runHook("before", file: file).exitCode, 0)
        try vault.writeFile("Home.md", text: "[[Old]] [[New]]")
        let broken = try runHook("after", file: file)
        XCTAssertEqual(broken.exitCode, 2)
        XCTAssertTrue(broken.errorOutput.contains("“New”"), broken.errorOutput)
        XCTAssertFalse(broken.errorOutput.contains("“Old”"), broken.errorOutput)
    }

    func testAWarningIsHandedOnWithoutAnError() throws {
        let vault = try makeVault([".obsidian/types.json": #"{"types":{"due":"date"}}"#])
        let file = vault.location(of: "Made.md")
        XCTAssertEqual(try runHook("before", file: file).exitCode, 0)
        try vault.writeFile("Made.md", text: "---\ndue: soon\n---\n")
        let outcome = try runHook("after", file: file)
        XCTAssertEqual(outcome.exitCode, 0)
        XCTAssertTrue(outcome.output.contains("additionalContext"), outcome.output)
        XCTAssertTrue(outcome.output.contains("property-type-mismatch"), outcome.output)
    }

    func testOtherFilesAreLeftAlone() throws {
        let vault = try makeVault(["script.py": ""])
        let outside = try TemporaryVault.make(files: ["Readme.md": "[[Lost]]"], for: self)
        for file in [vault.location(of: "script.py"), outside.location(of: "Readme.md")] {
            for moment in ["before", "after"] {
                let outcome = try runHook(moment, file: file)
                XCTAssertEqual(outcome.exitCode, 0, "\(file.path) \(moment)")
                XCTAssertEqual(outcome.output + outcome.errorOutput, "")
            }
        }
    }

    func testAccessThatIsRefusedReachesTheAgent() throws {
        let vault = try makeVault(["Home.md": ""])
        let file = vault.location(of: "Home.md")
        let before = try runHook("before", file: file, refusing: vault.root)
        XCTAssertEqual(before.exitCode, 1, "The edit goes on.")
        XCTAssertTrue(before.errorOutput.contains("macOS refused access"), before.errorOutput)
        let after = try runHook("after", file: file, refusing: vault.root)
        XCTAssertEqual(after.exitCode, 2)
        XCTAssertTrue(after.errorOutput.contains("Privacy & Security"), after.errorOutput)
    }

    func testAMissingCommandIsNamed() throws {
        let vault = try makeVault(["Home.md": ""])
        let outcome = try runHook("after", file: vault.location(of: "Home.md"), command: "/nowhere/graphite")
        XCTAssertEqual(outcome.exitCode, 1)
        XCTAssertTrue(outcome.errorOutput.contains("not installed"), outcome.errorOutput)
    }
}
