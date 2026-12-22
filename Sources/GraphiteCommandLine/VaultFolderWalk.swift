/**
 * File: VaultFolderWalk.swift
 * ---------------------------
 * Layer: Command Line
 * Description: Finds the vault a path is in, and lists the names of all its files by walking its folders.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// Where a vault is, found from a path inside it.
enum VaultLocator {
    static let configurationFolderName = ".obsidian"

    enum Failure: Error, Equatable {
        case notInAVault
        /// The folders above the path could not be looked into, so whether it is in a vault is not known.
        case refused(location: URL, reason: UnknownFileContents)
    }

    /// The nearest folder that holds `.obsidian`, from the path itself upwards.
    static func vaultRoot(holding location: URL, access: VaultFileAccess) -> Result<URL, Failure> {
        var folder = location.standardizedFileURL
        while true {
            switch access.status(at: folder.appending(path: configurationFolderName)) {
            case .success(let status) where status.kind == .folder: return .success(folder)
            case .success, .failure(.failed(.ENOENT)), .failure(.failed(.ENOTDIR)): break
            case .failure(let reason): return .failure(.refused(location: folder, reason: reason))
            }
            let parent = folder.deletingLastPathComponent().standardizedFileURL
            guard parent.path != folder.path else { return .failure(.notInAVault) }
            folder = parent
        }
    }
}

/// The names of a vault's files, with the folders that could not be listed.
struct VaultFolderWalk: Sendable {
    struct UnlistedFolder: Equatable, Sendable {
        let path: VaultPath
        let reason: UnknownFileContents
    }

    private(set) var files: [VaultPath] = []
    private(set) var unlistedFolders: [UnlistedFolder] = []

    /// Walks every folder but hidden ones, as Obsidian does. A symbolic link to a folder is followed, unless it leads back to
    /// a folder the walk is already inside.
    ///
    /// - Throws: `UnknownFileContents` when the vault's own folder cannot be listed. A folder inside it that cannot be is
    ///   kept in `unlistedFolders`.
    init(root: URL, access: VaultFileAccess) throws(UnknownFileContents) {
        let rootEntries = try access.entries(ofFolderAt: root).get()
        let rootIdentity = try access.status(at: root).get().identity
        var waitingFolders = [Folder(path: .root, enclosingFolders: [rootIdentity], entries: rootEntries)]
        while let folder = waitingFolders.popLast() {
            for entry in folder.entries where !entry.name.hasPrefix(".") {
                guard let path = try? folder.path.appending(entry.name) else { continue } // No link could reach a file of such a name.
                let location = root.appending(path: path.rawValue)
                switch entry.kind {
                case .file: files.append(path)
                case .other: break
                case .folder, nil:
                    if let subfolder = subfolder(at: location, path: path, inside: folder, access: access) { waitingFolders.append(subfolder) }
                }
            }
        }
    }

    private struct Folder {
        let path: VaultPath
        let enclosingFolders: Set<VaultFileAccess.ItemIdentity>
        let entries: [VaultFileAccess.FolderEntry]
    }

    /// The folder at a location with its entries; nil, after noting a file or a folder that cannot be listed, for anything else.
    private mutating func subfolder(at location: URL, path: VaultPath, inside folder: Folder, access: VaultFileAccess) -> Folder? {
        guard case .success(let status) = access.status(at: location) else { return nil } // A link to nothing, or an item just deleted.
        switch status.kind {
        case .other: return nil
        case .file: files.append(path); return nil
        case .folder: break
        }
        guard !folder.enclosingFolders.contains(status.identity) else { return nil }
        switch access.entries(ofFolderAt: location) {
        case .success(let entries): return Folder(path: path, enclosingFolders: folder.enclosingFolders.union([status.identity]), entries: entries)
        case .failure(let reason): unlistedFolders.append(UnlistedFolder(path: path, reason: reason)); return nil
        }
    }
}
