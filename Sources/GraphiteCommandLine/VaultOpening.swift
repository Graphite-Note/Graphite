/**
 * File: VaultOpening.swift
 * ------------------------
 * Layer: Command Line
 * Description: Opens the vault a command works in: finds its folder, lists its files, and says what to do when macOS
 *              refuses access or never answers.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import System

/// A vault whose files are listed.
struct OpenVault: Sendable {
    /// The vault's folder itself, never a link to it: the index lists no files through a link, and each vault has one lock.
    let root: URL
    /// The folder as the caller names it.
    let namedRoot: URL
    let walk: VaultFolderWalk

    /// Where a location is in the vault; nil for one outside it.
    func path(of location: URL) -> VaultPath? {
        // As written first, so a linked folder inside the vault keeps its name there. The vault and the location may also be
        // written through different links (`/tmp` and `/private/tmp`).
        Self.path(of: location.withoutDotSegments, in: namedRoot.withoutDotSegments)
            ?? Self.path(of: location.withoutDotSegments, in: root.withoutDotSegments)
            ?? Self.path(of: location.withoutLinks, in: root.withoutLinks)
    }

    private static func path(of location: URL, in root: URL) -> VaultPath? {
        let rootPath = root.path(percentEncoded: false), path = location.path(percentEncoded: false)
        if path == rootPath { return .root }
        guard path.hasPrefix(rootPath + "/") else { return nil }
        return try? VaultPath(String(path.dropFirst(rootPath.count + 1))) // A name no vault file can have.
    }
}

extension URL {
    /// The location without `.`, `..` and an ending slash, by its text alone. `standardizedFileURL` looks at the disk: it writes
    /// `/private/tmp` as `/tmp` only for what exists, so a new file would seem to be outside its own vault.
    var withoutDotSegments: URL { URL(filePath: FilePath(absoluteURL.path(percentEncoded: false)).lexicallyNormalized().string, directoryHint: .notDirectory) }

    /// The location with every symbolic link on the way resolved, as far as it exists.
    fileprivate var withoutLinks: URL {
        var existing = FilePath(absoluteURL.path(percentEncoded: false)).lexicallyNormalized(), missing: [FilePath.Component] = []
        while true {
            if let resolved = realpath(existing.string, nil) {
                defer { free(resolved) }
                return URL(filePath: missing.reversed().reduce(FilePath(String(cString: resolved))) { path, component in path.appending(component) }.string,
                           directoryHint: .notDirectory)
            }
            guard let component = existing.lastComponent else { return withoutDotSegments }
            missing.append(component)
            existing.removeLastComponent()
        }
    }
}

struct VaultOpening: Sendable {
    let tool: CommandLineTool

    /// The vault a file is in, or the one named for it.
    func open(holding location: URL, named vault: URL?) async throws(CommandFailure) -> OpenVault {
        if let vault { return try await open(root: vault) }
        guard let root = try await root(holding: location) else { throw Self.notInAVault(location) }
        return try await open(root: root)
    }

    /// The folder of the vault a location is in; nil when it is in none.
    func root(holding location: URL) async throws(CommandFailure) -> URL? {
        let access = tool.access
        guard let answer = await AccessDeadline.answer(of: { VaultLocator.vaultRoot(holding: location, access: access) }, before: tool.accessDeadline) else {
            throw Self.noAnswer(for: location)
        }
        switch answer {
        case .success(let root): return root
        case .failure(.notInAVault): return nil
        case .failure(.refused(let folder, let reason)): throw Self.refused(folder, reason: reason)
        }
    }

    func open(root: URL) async throws(CommandFailure) -> OpenVault {
        let access = tool.access
        // Only the first listing can meet a privacy prompt; the whole walk of a large vault may take longer than one is waited for.
        guard let firstListing = await AccessDeadline.answer(of: { access.entries(ofFolderAt: root) }, before: tool.accessDeadline) else {
            throw Self.noAnswer(for: root)
        }
        if case .failure(let reason) = firstListing { throw Self.refused(root, reason: reason) }
        let folder = URL(filePath: root.withoutLinks.path(percentEncoded: false), directoryHint: .isDirectory)
        do {
            return OpenVault(root: folder, namedRoot: root, walk: try VaultFolderWalk(root: folder, access: access))
        } catch { throw Self.refused(root, reason: error) }
    }

    static func notInAVault(_ location: URL) -> CommandFailure {
        CommandFailure("\(location.path(percentEncoded: false)) is in no vault: no folder above it holds .obsidian. Name the vault with --vault.")
    }

    private static func refused(_ folder: URL, reason: UnknownFileContents) -> CommandFailure {
        let path = folder.path(percentEncoded: false)
        guard reason == .permissionDenied else {
            return CommandFailure("\(path) cannot be read: \(DiagnosticPresenter.reason(for: reason)). Nothing was done.")
        }
        return CommandFailure("""
            macOS refused access to \(path), so nothing was done. Allow the app that runs this command (a terminal, or the agent's app) \
            under System Settings > Privacy & Security > Files and Folders, or Full Disk Access, and run it again.
            """)
    }

    private static func noAnswer(for location: URL) -> CommandFailure {
        CommandFailure("""
            macOS gave no answer for \(location.path(percentEncoded: false)) within \(AccessDeadline.standard.components.seconds) seconds, so nothing was \
            done. It is probably asking for permission in a window: answer it, or allow the app that runs this command under \
            System Settings > Privacy & Security > Files and Folders, and run it again.
            """)
    }
}
