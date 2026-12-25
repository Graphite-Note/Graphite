/**
 * File: MathSnippetVaultFiles.swift
 * ---------------------------------
 * Layer: Core
 * Description: Reading LaTeX Suite's settings and snippet files from a vault, telling whether they changed, and writing
 *              the settings back.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

/// What a vault holds for Math Snippets, read at one moment.
public struct MathSnippetVaultFiles: Equatable, Sendable {
    public private(set) var settings: MathSnippetSettings
    /// Whether the vault has LaTeX Suite's data.json. Without it the defaults are used, and
    /// the file is made only when something is changed.
    public let hasSettingsFile: Bool
    public let snippetSources: [MathSnippetSource]
    public let variableSources: [MathSnippetSource]
    /// The snippet files that could not be read.
    public let problems: [MathSnippetProblem]
    /// Every place read or looked for, with its date and size then; no stamp for one that was not there.
    public let watchedPaths: Set<String>
    public let stamps: [String: SettingsFileStamp]

    /// The same files with settings that are being written.
    public func with(_ settings: MathSnippetSettings) -> MathSnippetVaultFiles {
        var files = self
        files.settings = settings
        return files
    }
}

/// The places a reading looks at, each with its date and size from before it was read: a file that another app writes
/// during the reading has another date afterwards, and is read again.
private struct MathSnippetWatchedPlaces {
    private(set) var paths: Set<String> = []
    private(set) var stamps: [String: SettingsFileStamp] = [:]

    mutating func add(_ path: String, in store: VaultStore) {
        if paths.insert(path).inserted { stamps[path] = store.mathSnippetFileStamp(at: path) }
    }
}

extension VaultStore {
    /// The largest snippet file read.
    private static let maximumSnippetFileBytes = 1_048_576

    /// Reads the vault's data.json, and the snippet files it names.
    public nonisolated func mathSnippetFiles(defaults: MathSnippetDefaults) async throws -> MathSnippetVaultFiles {
        var watchedPlaces = MathSnippetWatchedPlaces(), problems: [MathSnippetProblem] = []
        watchedPlaces.add(MathSnippetSettings.relativePath, in: self)
        let (settings, hasSettingsFile) = try await readSettingsFile(at: MathSnippetSettings.relativePath, as: { data in
            (try MathSnippetSettings(data: data, defaults: defaults), data != nil)
        })
        func sources(isInFile: Bool, location: MathSnippetSettings.Field, text: MathSnippetSettings.Field, name: String) async -> [MathSnippetSource] {
            guard isInFile else { return [MathSnippetSource(name: name, text: settings[text])] }
            let files = await snippetFiles(at: settings[location], watchedPlaces: &watchedPlaces)
            guard !files.isEmpty else {
                problems.append(MathSnippetProblem(name: settings[location].isEmpty ? name : settings[location], line: nil, reason: .fileNotFound))
                return []
            }
            return files
        }
        let variableSources = await sources(isInFile: settings[.loadsVariablesFromFile], location: .variablesFile, text: .snippetVariables,
                                            name: "Snippet variables")
        let snippetSources = await sources(isInFile: settings[.loadsSnippetsFromFile], location: .snippetsFile, text: .snippets, name: "Snippets")
        return MathSnippetVaultFiles(settings: settings, hasSettingsFile: hasSettingsFile, snippetSources: snippetSources, variableSources: variableSources,
                                     problems: problems, watchedPaths: watchedPlaces.paths, stamps: watchedPlaces.stamps)
    }

    /// A snippet file, or every file in a snippet folder and the folders in it, in the order
    /// of their names. A place outside the vault is out of Graphite's reach.
    private nonisolated func snippetFiles(at location: String, watchedPlaces: inout MathSnippetWatchedPlaces) async -> [MathSnippetSource] {
        guard let path = try? VaultPath(location), path != .root, let url = try? path.url(in: root) else { return [] } // Outside the vault.
        // A file is watched under the location's own spelling too, so its coming is noticed.
        watchedPlaces.add(location, in: self)
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true // Not there: no folder.
        let locations = isFolder ? filePaths(under: path, watchedPlaces: &watchedPlaces).map(\.rawValue) : [location]
        var sources: [MathSnippetSource] = []
        for location in locations.sorted() {
            watchedPlaces.add(location, in: self)
            guard let snapshot = try? await read(VaultPath(location), maximumBytes: Self.maximumSnippetFileBytes), // Not read: no snippets.
                  let text = String(data: snapshot.data, encoding: .utf8) else { continue }
            sources.append(MathSnippetSource(name: location, text: text))
        }
        return sources
    }

    /// Every folder on the way is watched: its date changes with a file that is added, renamed or removed in it.
    private nonisolated func filePaths(under folder: VaultPath, watchedPlaces: inout MathSnippetWatchedPlaces) -> [VaultPath] {
        watchedPlaces.add(folder.rawValue, in: self)
        let entries = (try? listedChildren(of: folder)) ?? [] // Not listed: no snippets, reported as a missing file.
        var paths: [VaultPath] = []
        for entry in entries {
            if entry.isDirectory { paths += filePaths(under: entry.path, watchedPlaces: &watchedPlaces) } else { paths.append(entry.path) }
        }
        return paths
    }

    /// The date and size of each of `paths` that is there, asked of the file system alone.
    public nonisolated func mathSnippetFileStamps(at paths: Set<String>) async -> [String: SettingsFileStamp] {
        var stamps: [String: SettingsFileStamp] = [:]
        for path in paths { stamps[path] = mathSnippetFileStamp(at: path) }
        return stamps
    }

    /// Nil for a file that is not there, so its coming is a change.
    fileprivate nonisolated func mathSnippetFileStamp(at path: String) -> SettingsFileStamp? {
        let values = try? root.appendingPathComponent(path).resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) // Not there.
        return values.map { values in SettingsFileStamp(modified: values.contentModificationDate, size: values.fileSize) }
    }

    /// Writes what differs from `previous` into the vault's data.json, which is made when it
    /// is not there. The other keys, and what Obsidian changed meanwhile, stay.
    public func saveMathSnippetSettings(_ settings: MathSnippetSettings, changedFrom previous: MathSnippetSettings) throws {
        guard settings != previous else { return }
        try saveConfiguration(at: MathSnippetSettings.relativePath) { existingData in
            try settings.mergedData(existingData: existingData, changedFrom: previous)
        }
    }

    /// Whether Obsidian's own list of community plugins has LaTeX Suite on in this vault.
    public nonisolated func usesLaTeXSuiteInObsidian() async throws -> Bool {
        try await readSettingsFile(at: CommunityPluginList.obsidianConfigurationPath, as: { data in
            try CommunityPluginList(configurationData: data).enabledIdentifiers.contains(CommunityPluginList.laTeXSuiteIdentifier)
        })
    }
}
