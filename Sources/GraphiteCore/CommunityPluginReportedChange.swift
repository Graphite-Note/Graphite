/**
 * File: CommunityPluginReportedChange.swift
 * -----------------------------------------
 * Layer: Core
 * Description: One file or folder of the vault that changed outside the plugins, as the plugins' runtime is told of it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

/// A changed item with its size and dates, read off the main thread and turned into the runtime's message on it.
public struct CommunityPluginReportedChange: Sendable {
    public let path: String
    /// What is there now; nil when nothing is, or when it cannot be told, and then the runtime asks for itself.
    private let entry: CommunityPluginListedEntry?

    public init(path: String, root: URL) {
        self.path = path
        entry = Self.entry(at: path, root: root)
    }

    private static func entry(at path: String, root: URL) -> CommunityPluginListedEntry? {
        guard let vaultPath = try? VaultPath(path), let location = try? vaultPath.url(in: root), // Outside the vault: the runtime is refused.
              let values = try? location.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]) // Gone.
        else { return nil }
        return CommunityPluginListedEntry(path: vaultPath, values: values)
    }

    public var message: [String: Any] {
        guard let entry else { return ["path": path, "isReloadNeeded": true] }
        let stat = CommunityPluginVaultBridge.statDictionary(isFolder: entry.isFolder, size: entry.size, modified: entry.modified, created: entry.created)
        return ["path": path, "stat": stat]
    }
}
