/**
 * File: VaultOpening.swift
 * ------------------------
 * Layer: Command Line
 * Description: Opens the vault a command works in: finds its folder, lists its files, and says what to do when macOS
 *              refuses access or never answers.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// A vault whose files are listed.
struct OpenVault: Sendable {
    let root: URL
    let walk: VaultFolderWalk

    /// Where a location is in the vault; nil for one outside it.
    func path(of location: URL) -> VaultPath? {
        let rootPath = Self.pathWithoutEndingSlash(of: root), path = Self.pathWithoutEndingSlash(of: location)
        if path == rootPath { return .root }
        guard path.hasPrefix(rootPath + "/") else { return nil }
        return try? VaultPath(String(path.dropFirst(rootPath.count + 1))) // A name no vault file can have.
    }

    private static func pathWithoutEndingSlash(of location: URL) -> String {
        let path = location.standardizedFileURL.path(percentEncoded: false)
        return path.hasSuffix("/") ? String(path.dropLast()) : path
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
        do { return OpenVault(root: root, walk: try VaultFolderWalk(root: root, access: access)) } catch { throw Self.refused(root, reason: error) }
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
