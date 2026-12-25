/**
 * File: SkillUpdateTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: The skill's update script beside a stand-in for Homebrew: when it looks, what it replaces, and that a
 *              newer copy, an edited file and a failed update lose nothing.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import GraphiteFixtures
import GraphiteTestSupport
import XCTest

@testable import GraphiteCommandLine

final class SkillUpdateTests: XCTestCase {
    private struct Outcome {
        let exitCode: Int32
        let output: String
        let errorOutput: String
    }

    private static let sourceFolder = FixtureFolders.repositoryRoot.appendingPathComponent("AgentSkills/graphite-vault")
    private var folder: TemporaryVault!
    private var skill: URL { folder.root.appendingPathComponent("skill folder/graphite-vault") }
    private var package: URL { folder.root.appendingPathComponent("prefix/opt/graphite-cli/share/graphite-cli/graphite-vault") }
    private var calls: URL { folder.root.appendingPathComponent("calls") }

    override func setUpWithError() throws {
        folder = try TemporaryVault.make(prefix: "SkillUpdate", for: self)
        for copy in [skill, package] {
            try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: Self.sourceFolder, to: copy)
            try setVersion("1.9.0", in: copy)
        }
        try makeCommand("brew", script: """
            case "$1" in
              --prefix) echo "\(folder.root.path)/prefix" ;;
              --repository) echo "\(folder.root.path)/tap" ;;
              *) echo "$*" >> "\(calls.path)" ;;
            esac
            """)
        try makeCommand("git", script: "exit 0")
    }

    private func makeCommand(_ name: String, script: String) throws {
        let commands = folder.root.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: commands, withIntermediateDirectories: true)
        let command = commands.appendingPathComponent(name)
        try "#!/bin/sh\n\(script)\n".write(to: command, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: command.path)
    }

    private func text(_ path: String, in copy: URL) throws -> String {
        try String(contentsOf: copy.appendingPathComponent(path), encoding: .utf8)
    }

    private func setVersion(_ version: String, in copy: URL) throws {
        let changed = try text("SKILL.md", in: copy).replacing(/version: ".*"/, with: "version: \"\(version)\"")
        try changed.write(to: copy.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    }

    private func upgradeCount() -> Int {
        ((try? String(contentsOf: calls, encoding: .utf8)) ?? "").split(separator: "\n").count { $0.hasPrefix("upgrade ") }
    }

    private func update(_ arguments: String...) throws -> Outcome {
        let process = Process()
        process.executableURL = skill.appendingPathComponent("scripts/update-skill.sh")
        process.arguments = arguments
        process.environment = ["PATH": "\(folder.root.path)/bin:/usr/bin:/bin"]
        let output = Pipe(), errorOutput = Pipe()
        process.standardOutput = output
        process.standardError = errorOutput
        try process.run()
        let outputText = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let errorText = String(decoding: errorOutput.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return Outcome(exitCode: process.terminationStatus, output: outputText, errorOutput: errorText)
    }

    func testTheSkillHasTheCommandsVersion() throws {
        XCTAssertTrue(try text("SKILL.md", in: Self.sourceFolder).contains("\n  version: \"\(CommandLineTool.version)\"\n"))
    }

    func testItLooksOnceInThirtyDaysUnlessAsked() throws {
        XCTAssertEqual(try update().exitCode, 0)
        XCTAssertEqual(upgradeCount(), 1)
        let second = try update()
        XCTAssertEqual(second.output + second.errorOutput, "")
        XCTAssertEqual(upgradeCount(), 1)
        XCTAssertEqual(try update("--now").exitCode, 0)
        XCTAssertEqual(upgradeCount(), 2)
        let lastCheck = skill.appendingPathComponent(".last-update-check").path
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -31 * 86_400)], ofItemAtPath: lastCheck)
        XCTAssertEqual(try update().exitCode, 0)
        XCTAssertEqual(upgradeCount(), 3)
    }

    func testANewerPackageReplacesTheCopyAndKeepsWhatWasThere() throws {
        try setVersion("1.10.0", in: package)
        for (copy, line) in [(package, "# From the package"), (skill, "# Edited by hand")] {
            let script = try text("scripts/check-edit-hook.sh", in: copy) + line + "\n"
            try script.write(to: copy.appendingPathComponent("scripts/check-edit-hook.sh"), atomically: false, encoding: .utf8)
        }
        let outcome = try update()
        XCTAssertEqual(outcome.exitCode, 0, outcome.errorOutput)
        XCTAssertTrue(outcome.output.contains("version 1.10.0"), outcome.output)
        for path in ["SKILL.md", "scripts/check-edit-hook.sh"] {
            XCTAssertEqual(try text(path, in: skill), try text(path, in: package))
        }
        XCTAssertTrue(try text("scripts/check-edit-hook.sh.old", in: skill).contains("# Edited by hand"))
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: skill.appendingPathComponent("scripts/check-edit-hook.sh").path))
    }

    func testANewerCopyIsKept() throws {
        try setVersion("1.10.0", in: skill)
        let outcome = try update()
        XCTAssertEqual(outcome.exitCode, 0)
        XCTAssertEqual(outcome.output, "")
        XCTAssertTrue(try text("SKILL.md", in: skill).contains("1.10.0"))
    }

    func testAFailedUpdateIsNamedAndTriedAgain() throws {
        try makeCommand("git", script: "echo 'could not resolve host' >&2; exit 1")
        let failed = try update()
        XCTAssertEqual(failed.exitCode, 1)
        XCTAssertTrue(failed.errorOutput.contains("could not resolve host"), failed.errorOutput)
        XCTAssertTrue(failed.errorOutput.contains("still works"), failed.errorOutput)
        XCTAssertEqual(upgradeCount(), 0)
        try makeCommand("git", script: "exit 0")
        XCTAssertEqual(try update().exitCode, 0)
        XCTAssertEqual(upgradeCount(), 1)
    }

    func testWithoutHomebrewItSaysWhereTheLatestIs() throws {
        try FileManager.default.removeItem(at: folder.root.appendingPathComponent("bin/brew"))
        let outcome = try update()
        XCTAssertEqual(outcome.exitCode, 0)
        XCTAssertTrue(outcome.output.contains("Graphite/releases"), outcome.output)
        XCTAssertEqual(try update().output, "")
    }
}
