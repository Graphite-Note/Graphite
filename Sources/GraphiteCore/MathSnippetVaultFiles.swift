/**
 * File: MathSnippetVaultFiles.swift
 * ---------------------------------
 * Layer: Core
 * Description: Reading LaTeX Suite's settings and snippet files from a vault, telling whether they changed, and writing
 *              the settings back.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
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

extension VaultStore {
    /// The largest snippet file read.
    private static let maximumSnippetFileBytes = 1_048_576

    /// Reads the vault's data.json, and the snippet files it names.
    public func mathSnippetFiles(defaults: MathSnippetDefaults) async throws -> MathSnippetVaultFiles {
        let data = try configurationData(at: MathSnippetSettings.relativePath)
        let settings = try MathSnippetSettings(data: data, defaults: defaults)
        var watchedPaths: Set<String> = [MathSnippetSettings.relativePath], problems: [MathSnippetProblem] = []
        func sources(isInFile: Bool, location: MathSnippetSettings.Field, text: MathSnippetSettings.Field, name: String) -> [MathSnippetSource] {
            guard isInFile else { return [MathSnippetSource(name: name, text: settings[text])] }
            let files = snippetFiles(at: settings[location])
            watchedPaths.formUnion(files.paths)
            guard !files.sources.isEmpty else {
                problems.append(MathSnippetProblem(name: settings[location].isEmpty ? name : settings[location], line: nil, reason: .fileNotFound))
                return []
            }
            return files.sources
        }
        let variableSources = sources(isInFile: settings[.loadsVariablesFromFile], location: .variablesFile, text: .snippetVariables, name: "Snippet variables")
        let snippetSources = sources(isInFile: settings[.loadsSnippetsFromFile], location: .snippetsFile, text: .snippets, name: "Snippets")
        return MathSnippetVaultFiles(settings: settings, hasSettingsFile: data != nil, snippetSources: snippetSources, variableSources: variableSources,
                                     problems: problems, watchedPaths: watchedPaths, stamps: await mathSnippetFileStamps(at: watchedPaths))
    }

    /// A snippet file, or every file in a snippet folder and the folders in it, in the order
    /// of their names. A place outside the vault is out of Graphite's reach.
    private func snippetFiles(at location: String) -> (sources: [MathSnippetSource], paths: Set<String>) {
        guard let path = try? VaultPath(location), path != .root, let url = try? path.url(in: root) else { return ([], []) } // Outside the vault.
        var locations: [String] = [], paths: Set<String> = [location]
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true // Not there: no folder.
        if isFolder {
            locations = filePaths(under: path).map(\.rawValue)
        } else {
            locations = [location]
        }
        paths.formUnion(locations)
        let sources = locations.sorted().compactMap { location -> MathSnippetSource? in
            guard let snapshot = try? read(VaultPath(location), maximumBytes: Self.maximumSnippetFileBytes), // Not read: no snippets.
                  let text = String(data: snapshot.data, encoding: .utf8) else { return nil }
            return MathSnippetSource(name: location, text: text)
        }
        return (sources, paths)
    }

    private func filePaths(under folder: VaultPath) -> [VaultPath] {
        let entries = (try? listedChildren(of: folder)) ?? [] // Not listed: no snippets, reported as a missing file.
        return entries.flatMap { entry in entry.isDirectory ? filePaths(under: entry.path) : [entry.path] }
    }

    /// The date and size of each of `paths` that is there, asked of the file system alone.
    public nonisolated func mathSnippetFileStamps(at paths: Set<String>) async -> [String: SettingsFileStamp] {
        var stamps: [String: SettingsFileStamp] = [:]
        for path in paths {
            let location = root.appendingPathComponent(path)
            // Not there: no stamp, so its coming is a change.
            guard let values = try? location.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { continue } // Not there.
            stamps[path] = SettingsFileStamp(modified: values.contentModificationDate, size: values.fileSize)
        }
        return stamps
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
    public func usesLaTeXSuiteInObsidian() throws -> Bool {
        let data = try configurationData(at: CommunityPluginList.obsidianConfigurationPath)
        return try CommunityPluginList(configurationData: data).enabledIdentifiers.contains(CommunityPluginList.laTeXSuiteIdentifier)
    }
}
