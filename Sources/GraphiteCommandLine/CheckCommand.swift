/**
 * File: CheckCommand.swift
 * ------------------------
 * Layer: Command Line
 * Description: graphite check: reads its options, finds the vault, checks the files and compares them with a baseline.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

struct CheckCommand: Sendable {
    static let usage = """
        graphite check <file or folder>... [options]

        Checks files of one vault. A folder is checked with everything in it.

          --json                      Print one JSON object (schemaVersion \(CheckReport.schemaVersion)) instead of lines of text.
          --vault <folder>            The vault, when no folder above the files holds .obsidian.
          --save-baseline <folder>    Note the problems the files have now, before an edit, and print nothing.
          --baseline <folder>         Report only problems that were not noted before the edit.
          --skip-outside-vault        Do nothing, successfully, for files that are in no vault.

        Errors:       unresolved-link, unresolved-embed, missing-heading, missing-block, missing-footnote,
                      invalid-frontmatter, invalid-base, incomplete-base, invalid-canvas, unreadable-file
        Warnings:     property-type-mismatch, unreadable-target
        Information:  drawing-without-editing-data, unverified-file, unverified-target

        Nothing is downloaded: files that are only in iCloud are reported as unverified, which is never an error.

        """

    private struct Request: Sendable {
        var locations: [URL]
        let vault: URL?
        let savedBaseline: CheckBaseline?
        let comparedBaseline: CheckBaseline?
        let printsJSON: Bool
        let skipsFilesOutsideVaults: Bool
    }

    let tool: CommandLineTool

    func run(_ arguments: [String]) async throws -> CommandLineTool.Result {
        var request = try request(from: arguments)
        guard let vault = try await openVault(for: &request) else { return CommandLineTool.Result(exitCode: .success) }
        let walk = vault.walk
        let checker = VaultChecker(root: vault.root, walk: walk, access: tool.access)
        let paths = try pathsToCheck(request, in: vault)
        var diagnostics = await checker.diagnostics(of: paths)
        diagnostics += walk.unlistedFolders.filter { folder in Self.isInside(folder.path, request: request, vault: vault) }
            .map { folder in VaultDiagnostic(path: folder.path, problem: .unknownFile(folder.reason)) }

        do {
            if let baseline = request.savedBaseline {
                try save(diagnostics, of: request.locations, checked: paths, vault: vault, in: baseline)
                return CommandLineTool.Result(exitCode: .success)
            }
            let findings = try request.comparedBaseline.map { baseline in try CheckReport.compare(diagnostics, with: baseline, root: vault.root) }
                ?? diagnostics.map { diagnostic in CheckReport.Finding(diagnostic: diagnostic, novelty: nil) }
            let report = CheckReport(vaultRoot: vault.root, checkedFileCount: paths.count, findings: findings)
            return CommandLineTool.Result(output: request.printsJSON ? try report.json() : report.text, exitCode: report.exitCode)
        } catch CheckBaseline.Failure.unreadable(let location) {
            throw CommandFailure("The baseline \(location.path(percentEncoded: false)) cannot be read. Nothing was compared.")
        } catch CheckBaseline.Failure.cannotWrite(let location, let reason) {
            throw CommandFailure("The baseline \(location.path(percentEncoded: false)) cannot be written: \(reason)")
        }
    }

    private func request(from arguments: [String]) throws(CommandFailure) -> Request {
        let options = try CommandArguments(arguments, flagNames: ["--json", "--skip-outside-vault"],
                                           valueNames: ["--vault", "--baseline", "--save-baseline"])
        guard !options.paths.isEmpty else { throw CommandFailure("Name a file or folder to check. `graphite help check` lists the options.") }
        let savedBaseline = options.value(of: "--save-baseline"), comparedBaseline = options.value(of: "--baseline")
        guard savedBaseline == nil || comparedBaseline == nil else {
            throw CommandFailure("Use --save-baseline before an edit and --baseline after it, not both.")
        }
        return Request(locations: options.paths.map(tool.location(ofArgument:)), vault: options.value(of: "--vault").map(tool.location(ofArgument:)),
                       savedBaseline: savedBaseline.map { path in CheckBaseline(directory: tool.location(ofArgument: path)) },
                       comparedBaseline: comparedBaseline.map { path in CheckBaseline(directory: tool.location(ofArgument: path)) },
                       printsJSON: options.has("--json"), skipsFilesOutsideVaults: options.has("--skip-outside-vault"))
    }

    /// The vault of the files, walked. Nil when they are in no vault and the caller asked to skip such files; those that are in
    /// none are then taken out of the request.
    private func openVault(for request: inout Request) async throws(CommandFailure) -> OpenVault? {
        let opening = VaultOpening(tool: tool)
        if let vault = request.vault { return try await opening.open(root: vault) }
        var roots: [URL] = []
        var locationsInVaults: [URL] = []
        for location in request.locations {
            guard let root = try await opening.root(holding: location) else {
                if request.skipsFilesOutsideVaults { continue }
                throw VaultOpening.notInAVault(location)
            }
            locationsInVaults.append(location)
            if !roots.contains(root) { roots.append(root) }
        }
        request.locations = locationsInVaults
        guard let root = roots.first else { return nil }
        guard roots.count == 1 else { throw CommandFailure("The files are in more than one vault. Check one vault at a time.") }
        return try await opening.open(root: root)
    }

    // MARK: The files

    /// The files the request names, and those inside the folders it names, each once.
    private func pathsToCheck(_ request: Request, in vault: OpenVault) throws(CommandFailure) -> [VaultPath] {
        var paths: Set<VaultPath> = []
        for location in request.locations {
            guard let path = vault.path(of: location) else {
                throw CommandFailure("\(location.path(percentEncoded: false)) is not in the vault \(vault.root.path(percentEncoded: false)).")
            }
            switch tool.access.status(at: location) {
            case .success(let status) where status.kind == .folder:
                // Of the pictures in a folder, only those named as drawings are opened: thousands of others have nothing to check.
                let prefix = path == .root ? "" : path.rawValue + "/"
                paths.formUnion(vault.walk.files.filter { file in file.rawValue.hasPrefix(prefix) && Self.isCheckedInAFolder(file) })
            // Obsidian's own files are no part of the notes.
            case .success where !path.rawValue.split(separator: "/").contains(where: { name in name.hasPrefix(".") }): paths.insert(path)
            case .success: continue
            // Before the edit that makes a file, it has no problems.
            case .failure(.failed(.ENOENT)) where request.savedBaseline != nil: continue
            case .failure(.failed(.ENOENT)): throw CommandFailure("There is no file \(location.path(percentEncoded: false)).")
            case .failure: paths.insert(path)
            }
        }
        return paths.sorted()
    }

    private static func isCheckedInAFolder(_ path: VaultPath) -> Bool {
        switch DocumentKind(path: path) {
        case .markdown, .base, .canvas: true
        case .image, .pdf: DrawingEditingDataCheck.isNamedLikeADrawing(path)
        case .media, .other: false
        }
    }

    private static func isInside(_ path: VaultPath, request: Request, vault: OpenVault) -> Bool {
        request.locations.contains { location in
            guard let checkedPath = vault.path(of: location) else { return false }
            return checkedPath == .root || path == checkedPath || path.rawValue.hasPrefix(checkedPath.rawValue + "/")
        }
    }

    // MARK: Before an edit

    private func save(_ diagnostics: [VaultDiagnostic], of locations: [URL], checked paths: [VaultPath], vault: OpenVault,
                      in baseline: CheckBaseline) throws(CheckBaseline.Failure) {
        let diagnosticsByPath = Dictionary(grouping: diagnostics, by: \.path)
        // A file named and not checked does not exist yet, and has no problems.
        let namedPaths = locations.compactMap { location in vault.path(of: location) }.filter { path in path != .root }
        for path in Set(paths).union(namedPaths) {
            try baseline.save(diagnosticsByPath[path] ?? [], ofFileAt: vault.root.appending(path: path.rawValue))
        }
    }
}
