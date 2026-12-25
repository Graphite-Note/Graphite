/**
 * File: CommunityPluginInventory.swift
 * ------------------------------------
 * Layer: Core
 * Description: Installed plugins, listed from their manifests, and the scan of their code for the modules they ask
 *              for.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 24/12/2026
 */

import Foundation

/// What Graphite can tell about a plugin before running it: whether it can load at all,
/// and which modules its code asks for that Graphite does not provide.
public struct CommunityPluginCompatibility: Equatable, Sendable {
    /// The Obsidian plugin API version Graphite's runtime follows (`apiVersion`). Parts it
    /// does not implement report themselves as unsupported when a plugin uses them.
    public static let providedApiVersion = "1.14.4"

    public enum Blocker: Equatable, Sendable {
        /// `isDesktopOnly`: Obsidian mobile does not load it either.
        case desktopOnly
        /// `minAppVersion` is newer than the API Graphite provides.
        case needsNewerApi(required: String)
        /// The package has no `main.js`.
        case missingMainScript
    }

    public enum ModuleKind: Equatable, Sendable {
        /// Node.js or Electron, which only Obsidian's desktop app has.
        case desktopOnly
        /// A part of CodeMirror that Obsidian does not give plugins either.
        case codeMirror
        /// A module Obsidian does not provide to plugins either.
        case unknown
    }

    public struct RequiredModule: Equatable, Sendable {
        public let name: String
        public let kind: ModuleKind
    }

    public let blockers: [Blocker]
    /// Modules the code mentions in `require(…)` that Graphite lacks. A plugin may only
    /// reach them on desktop, so they are reported rather than refused. Empty until
    /// `CommunityPluginModuleScanner` has read the code.
    public let missingModules: [RequiredModule]

    public var canLoad: Bool { blockers.isEmpty }

    static let desktopModuleNames: Set<String> = [
        "electron", "fs", "fs/promises", "path", "os", "child_process", "crypto", "http", "https", "net", "tls", "dns", "zlib",
        "stream", "util", "url", "events", "buffer", "assert", "worker_threads", "readline", "process", "module", "vm",
        "querystring", "string_decoder", "timers", "tty", "dgram", "cluster", "perf_hooks", "v8", "original-fs",
    ]

    /// The CodeMirror 6 and Lezer modules Obsidian gives plugins, which the runtime vendors
    /// (`Resources/CommunityPluginRuntime/Vendor/VERSIONS.md`): plugins that require them load.
    static let providedCodeMirrorModuleNames: Set<String> = [
        "@codemirror/autocomplete", "@codemirror/commands", "@codemirror/language", "@codemirror/lint", "@codemirror/search",
        "@codemirror/state", "@codemirror/view", "@lezer/common", "@lezer/highlight", "@lezer/lr",
    ]

    private static let requirePattern = CommunityPluginCompatibilityPattern.requirePattern.compiled()

    public static func assess(manifest: CommunityPluginManifest, mainScript: String?,
                              providedApiVersion: String = CommunityPluginCompatibility.providedApiVersion) -> Self {
        let withoutCode = assess(manifest: manifest, hasMainScript: mainScript != nil, providedApiVersion: providedApiVersion)
        return Self(blockers: withoutCode.blockers, missingModules: mainScript.map(missingModules(in:)) ?? [])
    }

    /// Whether the plugin can load, which takes its manifest and no reading of its code.
    public static func assess(manifest: CommunityPluginManifest, hasMainScript: Bool,
                              providedApiVersion: String = CommunityPluginCompatibility.providedApiVersion) -> Self {
        var blockers: [Blocker] = []
        if manifest.isDesktopOnly { blockers.append(.desktopOnly) }
        if let required = manifest.minimumApplicationVersion, ObsidianVersionNumber.compare(required, providedApiVersion) == .orderedDescending {
            blockers.append(.needsNewerApi(required: required))
        }
        return Self(blockers: hasMainScript ? blockers : blockers + [.missingMainScript], missingModules: [])
    }

    func listing(missingModules: [RequiredModule]) -> Self {
        Self(blockers: blockers, missingModules: missingModules)
    }

    static func missingModules(in mainScript: String) -> [RequiredModule] {
        let source = mainScript as NSString
        var seenNames: Set<String> = []
        var modules: [RequiredModule] = []
        for match in requirePattern.matches(in: mainScript, range: NSRange(location: 0, length: source.length)) {
            let name = source.substring(with: match.range(at: 1))
            guard name != "obsidian", !name.hasPrefix("."), !providedCodeMirrorModuleNames.contains(name), seenNames.insert(name).inserted else { continue }
            let baseName = name.hasPrefix("node:") ? String(name.dropFirst("node:".count)) : name
            let kind: ModuleKind
            if desktopModuleNames.contains(baseName) || desktopModuleNames.contains(String(baseName.split(separator: "/").first ?? "")) {
                kind = .desktopOnly
            } else if baseName.hasPrefix("@codemirror/") || baseName.hasPrefix("@lezer/") {
                kind = .codeMirror
            } else {
                kind = .unknown
            }
            modules.append(RequiredModule(name: baseName, kind: kind))
        }
        return modules.sorted { firstModule, secondModule in firstModule.name < secondModule.name }
    }
}

/// A plugin folder in `.obsidian/plugins`, read without running anything.
public struct InstalledCommunityPlugin: Identifiable, Equatable, Sendable {
    public var id: String { manifest.identifier }
    /// The plugin's folder, which Obsidian names after the identifier but does not require to.
    public let folder: VaultPath
    public let manifest: CommunityPluginManifest
    public let compatibility: CommunityPluginCompatibility

    public init(folder: VaultPath, manifest: CommunityPluginManifest, compatibility: CommunityPluginCompatibility) {
        self.folder = folder
        self.manifest = manifest
        self.compatibility = compatibility
    }
}

/// Everything the runtime needs to load a plugin.
public struct CommunityPluginPackage: Sendable {
    public let plugin: InstalledCommunityPlugin
    public let mainScript: String
    public let styles: String
}

/// A plugin folder that is not listed as a plugin, because it could not be read as one or holds one that is listed already.
public struct UnreadableCommunityPlugin: Identifiable, Equatable, Sendable {
    public var id: VaultPath { folder }
    public let folder: VaultPath
    public let reason: String
}

public struct CommunityPluginInventory: Equatable, Sendable {
    public let plugins: [InstalledCommunityPlugin]
    public let unreadableFolders: [UnreadableCommunityPlugin]

    public init(plugins: [InstalledCommunityPlugin] = [], unreadableFolders: [UnreadableCommunityPlugin] = []) {
        self.plugins = plugins
        self.unreadableFolders = unreadableFolders
    }
}

public extension VaultStore {
    /// The largest `main.js` Graphite reads. Obsidian sets no limit; the largest popular
    /// plugins bundle about 10 MB.
    static let maximumPluginScriptBytes = 48 * 1_048_576
    static let maximumPluginStylesBytes = 8 * 1_048_576

    /// Every plugin folder in `.obsidian/plugins`, sorted by name, from their manifests and
    /// the size of their code: `main.js` is not read, so the listing stays small however
    /// large the plugins are. `CommunityPluginModuleScanner` reads it for the Settings page.
    /// A plugin that is in several folders (a copy kept beside it, or one iCloud made: "dataview 2") is listed once, from
    /// the folder named after its identifier, or else the last; the others are listed with that as the reason.
    nonisolated func installedCommunityPlugins() async throws -> CommunityPluginInventory {
        let pluginsFolder = try VaultPath(CommunityPluginList.pluginsFolderPath)
        guard try isThere(pluginsFolder) else { return CommunityPluginInventory(plugins: [], unreadableFolders: []) }
        var pluginsByIdentifier: [String: InstalledCommunityPlugin] = [:]
        var unreadableFolders: [UnreadableCommunityPlugin] = []
        for folder in try VaultFolderReader.foldersAsObsidianListsThem(in: pluginsFolder, root: root) {
            // Math Snippets keeps its settings in LaTeX Suite's folder in a vault without the plugin.
            if folder.name == CommunityPluginList.laTeXSuiteIdentifier, try !isThere(folder.appending("manifest.json")) { continue }
            do {
                let manifestSnapshot = try await read(folder.appending("manifest.json"), maximumBytes: CommunityPluginManifest.maximumManifestBytes)
                let manifest = try CommunityPluginManifest(manifestData: manifestSnapshot.data)
                let mainScriptPath = try folder.appending("main.js")
                let hasMainScript = try isThere(mainScriptPath)
                if hasMainScript { try Self.checkPluginScriptSize(at: mainScriptPath.url(in: root)) }
                let plugin = InstalledCommunityPlugin(folder: folder, manifest: manifest,
                                                      compatibility: .assess(manifest: manifest, hasMainScript: hasMainScript))
                guard let listedPlugin = pluginsByIdentifier[plugin.id] else {
                    pluginsByIdentifier[plugin.id] = plugin
                    continue
                }
                let (usedPlugin, otherPlugin) = listedPlugin.folder.name == plugin.id ? (listedPlugin, plugin) : (plugin, listedPlugin)
                pluginsByIdentifier[plugin.id] = usedPlugin
                let problem = CommunityPluginListingProblem.samePluginInFolder(name: usedPlugin.folder.name)
                unreadableFolders.append(UnreadableCommunityPlugin(folder: otherPlugin.folder, reason: problem.localizedDescription))
            } catch {
                unreadableFolders.append(UnreadableCommunityPlugin(folder: folder, reason: error.localizedDescription))
            }
        }
        let plugins = pluginsByIdentifier.values.sorted { firstPlugin, secondPlugin in
            let order = firstPlugin.manifest.name.localizedStandardCompare(secondPlugin.manifest.name)
            return order == .orderedSame ? firstPlugin.id < secondPlugin.id : order == .orderedAscending
        }
        return CommunityPluginInventory(plugins: plugins, unreadableFolders: unreadableFolders)
    }

    private static func checkPluginScriptSize(at location: URL) throws {
        let size = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        if size > maximumPluginScriptBytes { throw CommunityPluginListingProblem.scriptTooLarge }
    }

    /// The plugin's code and styles, read again so the runtime loads what is on disk now.
    nonisolated func communityPluginPackage(for plugin: InstalledCommunityPlugin) async throws -> CommunityPluginPackage {
        let mainScriptData = try await read(plugin.folder.appending("main.js"), maximumBytes: Self.maximumPluginScriptBytes).data
        let stylesPath = try plugin.folder.appending("styles.css")
        let styles = try isThere(stylesPath)
            ? ObsidianStyleFiles.styleSheet(from: await read(stylesPath, maximumBytes: Self.maximumPluginStylesBytes).data) : ""
        return CommunityPluginPackage(plugin: plugin, mainScript: String(decoding: mainScriptData, as: UTF8.self), styles: styles)
    }
}

/// Why a plugin's folder, or the vault's files, were not listed for plugins.
enum CommunityPluginListingProblem: LocalizedError {
    case scriptTooLarge
    case samePluginInFolder(name: String)
    case listingIsClosed

    var errorDescription: String? {
        switch self {
        case .scriptTooLarge: "This plugin's main.js is too large for Graphite to read."
        case .samePluginInFolder(let folderName): "This folder holds the same plugin as “\(folderName)”, which is the one used."
        case .listingIsClosed: "This list of the vault's files is no longer open."
        }
    }
}

/// Finds the modules plugins' code asks for, for the Settings page. It reads each `main.js`
/// and goes through all of it, so this is its own actor, apart from the vault's store, and
/// note opening and saving never queue behind it. A plugin whose file has the same size and
/// date is not read again.
public actor CommunityPluginModuleScanner {
    private struct FileVersion: Equatable {
        let size: Int
        let modified: Date?
    }

    private var scans: [URL: (version: FileVersion, modules: [CommunityPluginCompatibility.RequiredModule])] = [:]
    private let findModules: @Sendable (String) -> [CommunityPluginCompatibility.RequiredModule]

    public init() {
        findModules = { mainScript in CommunityPluginCompatibility.missingModules(in: mainScript) }
    }

    /// - Parameter findModules: What reads a plugin's code; given here to count how often it runs.
    init(findModules: @escaping @Sendable (String) -> [CommunityPluginCompatibility.RequiredModule]) {
        self.findModules = findModules
    }

    /// The inventory with what the scans found. Only plugins scanned before fill in unless
    /// `isReadingCode` is true.
    public func inventory(_ inventory: CommunityPluginInventory, root: URL, isReadingCode: Bool) -> CommunityPluginInventory {
        let plugins = inventory.plugins.map { plugin -> InstalledCommunityPlugin in
            guard plugin.compatibility.blockers.contains(.missingMainScript) == false,
                  let location = try? plugin.folder.appending("main.js").url(in: root), // A folder name no path holds has nothing to scan.
                  let modules = modules(at: location, isReadingCode: isReadingCode) else { return plugin }
            return InstalledCommunityPlugin(folder: plugin.folder, manifest: plugin.manifest,
                                            compatibility: plugin.compatibility.listing(missingModules: modules))
        }
        return CommunityPluginInventory(plugins: plugins, unreadableFolders: inventory.unreadableFolders)
    }

    private func modules(at location: URL, isReadingCode: Bool) -> [CommunityPluginCompatibility.RequiredModule]? {
        // A file that cannot be read lists no modules, which are only reported, never required.
        guard let values = try? location.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil } // See above.
        let version = FileVersion(size: values.fileSize ?? 0, modified: values.contentModificationDate)
        if let scan = scans[location], scan.version == version { return scan.modules }
        guard isReadingCode, version.size <= VaultStore.maximumPluginScriptBytes,
              let code = try? SteadyFileBytes.read(location) else { return nil } // As above.
        let modules = findModules(String(decoding: code, as: UTF8.self))
        scans[location] = (version, modules)
        return modules
    }
}

/// The constant patterns of `CommunityPluginCompatibility`; `StaticPatternTests` compiles every case.
enum CommunityPluginCompatibilityPattern: String, StaticPatternSet {
    case requirePattern = #"\brequire\(\s*["']([^"'\s]{1,200})["']\s*\)"#
}
