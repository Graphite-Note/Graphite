import Foundation

/// A plugin listed in Obsidian's community directory
/// (`obsidianmd/obsidian-releases/community-plugins.json`).
public struct CommunityPluginDirectoryEntry: Decodable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let author: String
    public let description: String
    /// The GitHub repository the releases come from, `owner/name`.
    public let repo: String

    public init(id: String, name: String, author: String, description: String, repo: String) {
        self.id = id; self.name = name; self.author = author; self.description = description; self.repo = repo
    }

    /// The entries matching `query` in their name, description, author or identifier, best
    /// first: the plugin with that name, names that start with it, names that contain it, then
    /// the rest, each group in the directory's order. Searching "Tasks" finds Tasks first,
    /// not every plugin that mentions tasks.
    public static func search(_ entries: [Self], for query: String) -> [Self] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        guard !trimmedQuery.isEmpty else { return entries }
        func rank(of entry: Self) -> Int? {
            if entry.name.compare(trimmedQuery, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame { return 0 }
            if entry.name.range(of: trimmedQuery, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil { return 1 }
            if entry.name.containsSearchText(trimmedQuery) { return 2 }
            let otherFields = [entry.description, entry.author, entry.id]
            return otherFields.contains { field in field.containsSearchText(trimmedQuery) } ? 3 : nil
        }
        let rankedEntries = entries.enumerated().compactMap { position, entry in rank(of: entry).map { entryRank in (entryRank, position, entry) } }
        return rankedEntries.sorted { first, second in (first.0, first.1) < (second.0, second.1) }.map { ranked in ranked.2 }
    }
}

/// The entries of one of Obsidian's community directories that can be read. Hundreds of people write them: one entry
/// without its author, say, is left out rather than keeping every plugin or theme from being listed.
enum CommunityDirectoryEntryList<Entry: Decodable> {
    private struct ReadableEntry: Decodable {
        let entry: Entry?
        init(from decoder: any Decoder) { entry = try? Entry(from: decoder) } // Not readable: left out, as said above.
    }

    /// `nil` when the bytes are not a list, or one of which no entry can be read.
    static func entries(in data: Data) -> [Entry]? {
        do {
            let list = try JSONDecoder().decode([ReadableEntry].self, from: data)
            let entries = list.compactMap(\.entry)
            return entries.isEmpty && !list.isEmpty ? nil : entries
        } catch { return nil }
    }
}

/// Installs community plugins the way Obsidian does: the plugin's current manifest from its
/// repository names the release, and that GitHub release's `main.js`, `manifest.json` and
/// `styles.css` are written into `.obsidian/plugins/<id>/`. A plugin's `data.json` (its
/// settings) is never touched, so an update keeps them. Nothing runs during installation.
public struct CommunityPluginInstaller: Sendable {
    public let store: VaultStore
    private let session: URLSession

    public static let directoryAddress = "https://raw.githubusercontent.com/obsidianmd/obsidian-releases/HEAD/community-plugins.json"
    /// Graphite's own plugins (`Plugins/graphite-plugins.json` in Graphite's repository), in the same form as
    /// Obsidian's directory, read from the repository so that a plugin joins the list without a new release of the app.
    public static let graphitePluginsAddress = "https://raw.githubusercontent.com/Graphite-Note/Graphite/HEAD/Plugins/graphite-plugins.json"
    static let maximumDirectoryBytes = 16 * 1_048_576
    static let maximumSmallFileBytes = 1_048_576

    public init(store: VaultStore, session: URLSession = .shared) {
        self.store = store
        self.session = session
    }

    // MARK: The directory

    public func directory() async throws -> [CommunityPluginDirectoryEntry] {
        let data = try await download(Self.directoryAddress, maximumBytes: Self.maximumDirectoryBytes, isOptional: false) ?? Data()
        guard let entries = Self.usableEntries(in: data) else {
            throw GraphiteError.invalidFile("Obsidian's list of community plugins could not be read.")
        }
        return entries
    }

    /// Graphite's own plugins, listed above Obsidian's directory. Empty when the list is missing, cannot be reached or
    /// cannot be read: it only brings a few plugins forward, and Obsidian's directory and installing by repository
    /// still list and install them.
    public func graphitePlugins() async -> [CommunityPluginDirectoryEntry] {
        do {
            let data = try await download(Self.graphitePluginsAddress, maximumBytes: Self.maximumSmallFileBytes, isOptional: true)
            return data.flatMap(Self.usableEntries(in:)) ?? []
        } catch {
            return []
        }
    }

    /// The entries of a list in the form of Obsidian's directory whose repository and identifier are usable, `nil`
    /// when the bytes are not such a list.
    static func usableEntries(in data: Data) -> [CommunityPluginDirectoryEntry]? {
        CommunityDirectoryEntryList<CommunityPluginDirectoryEntry>.entries(in: data)?.filter { entry in
            Self.isUsableRepository(entry.repo) && CommunityPluginManifest.isUsableIdentifier(entry.id)
        }
    }

    /// `owner/name`, each part made of the characters GitHub allows.
    public static func isUsableRepository(_ repository: String) -> Bool {
        let parts = repository.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        return parts.count == 2 && parts.allSatisfy { part in
            !part.isEmpty && part != "." && part != ".." && part.unicodeScalars.allSatisfy(allowed.contains)
        }
    }

    /// The repository (`owner/name`) a person typed or pasted: its page's address on GitHub says the same.
    public static func repository(typedAs text: String) -> String? {
        var typedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for beginning in ["https://", "http://", "www.", "github.com/"] where typedText.lowercased().hasPrefix(beginning) {
            typedText = String(typedText.dropFirst(beginning.count))
        }
        // The address of the page's tab or of a heading on it ("?tab=readme-ov-file#install") names the same repository.
        typedText = String(typedText.prefix { character in character != "?" && character != "#" })
        if typedText.hasSuffix("/") { typedText.removeLast() }
        if typedText.hasSuffix(".git") { typedText.removeLast(4) }
        return isUsableRepository(typedText) ? typedText : nil
    }

    // MARK: Installing

    public struct Installation: Sendable {
        public let manifest: CommunityPluginManifest
        public let folder: VaultPath
        /// True when a release older than the newest was chosen, because the newest needs
        /// a newer plugin API than Graphite provides.
        public let isOlderReleaseForCompatibility: Bool
    }

    /// The release an install takes: the one the repository's current manifest names, or, as Obsidian does, the
    /// newest in `versions.json` whose `minAppVersion` fits when that one needs a newer plugin API than Graphite's.
    public struct Release: Sendable, Equatable {
        public let repository: String
        /// The repository's current manifest, whose name and identifier the release must keep.
        public let currentManifest: CommunityPluginManifest
        public let version: String
        public let isOlderReleaseForCompatibility: Bool
    }

    /// Installs or updates a plugin from its GitHub releases. `expectedIdentifier` is the
    /// directory's identifier, which the release's manifest must match.
    public func install(repository: String, expectedIdentifier: String?, providedApiVersion: String = CommunityPluginCompatibility.providedApiVersion) async throws -> Installation {
        try await install(release(repository: repository, expectedIdentifier: expectedIdentifier, providedApiVersion: providedApiVersion))
    }

    /// The release `install` would take now, read from the repository without writing anything, so that it can be
    /// named before it is downloaded and then installed as named (`install(_:)`).
    public func release(repository: String, expectedIdentifier: String?,
                        providedApiVersion: String = CommunityPluginCompatibility.providedApiVersion) async throws -> Release {
        guard Self.isUsableRepository(repository) else { throw GraphiteError.invalidPath(repository) }
        let rawBase = "https://raw.githubusercontent.com/\(repository)/HEAD/"
        guard let currentManifestData = try await download(rawBase + "manifest.json", maximumBytes: CommunityPluginManifest.maximumManifestBytes, isOptional: false) else {
            throw GraphiteError.unavailable("“\(repository)” has no manifest.json.")
        }
        let currentManifest = try CommunityPluginManifest(manifestData: currentManifestData)
        if let expectedIdentifier, currentManifest.identifier != expectedIdentifier {
            throw GraphiteError.invalidFile("The repository's plugin is “\(currentManifest.identifier)”, not “\(expectedIdentifier)”.")
        }
        var version = currentManifest.version
        var isOlderRelease = false
        if let required = currentManifest.minimumApplicationVersion, ObsidianVersionNumber.compare(required, providedApiVersion) == .orderedDescending {
            // As Obsidian does, an older release whose `minAppVersion` fits is chosen from versions.json.
            guard let versionsData = try await download(rawBase + "versions.json", maximumBytes: Self.maximumSmallFileBytes, isOptional: true),
                  let compatibleVersion = Self.newestCompatibleVersion(versionsData: versionsData, providedApiVersion: providedApiVersion) else {
                throw GraphiteError.unavailable("“\(currentManifest.name)” needs Obsidian \(required) or newer, and no older release works with the plugin API Graphite provides (\(providedApiVersion)).")
            }
            version = compatibleVersion
            isOlderRelease = true
        }
        guard !version.isEmpty, !version.contains("/"), !version.contains("..") else { throw GraphiteError.invalidFile("The plugin's version “\(version)” is not usable.") }
        return Release(repository: repository, currentManifest: currentManifest, version: version, isOlderReleaseForCompatibility: isOlderRelease)
    }

    /// The bytes `install(release)` downloads, from the sizes GitHub gives for the release's `main.js`, `manifest.json` and
    /// `styles.css`; nil when GitHub does not answer or the release has no `main.js`, so that a size is never guessed.
    public func downloadSize(of release: Release) async -> Int? {
        let address = "https://api.github.com/repos/\(release.repository)/releases/tags/\(release.version)"
        struct GitHubRelease: Decodable {
            struct Asset: Decodable { let name: String; let size: Int }
            let assets: [Asset]
        }
        do {
            guard let data = try await download(address, maximumBytes: Self.maximumSmallFileBytes, isOptional: true) else { return nil }
            let assets = try JSONDecoder().decode(GitHubRelease.self, from: data).assets
            let installed = assets.filter { asset in ["main.js", "manifest.json", "styles.css"].contains(asset.name) }
            guard installed.contains(where: { asset in asset.name == "main.js" }) else { return nil }
            return installed.reduce(0) { total, asset in total + asset.size }
        } catch {
            // The size only informs the question asked before the download: without it the question says so.
            return nil
        }
    }

    /// Installs `release`, the files of that version and no other.
    public func install(_ release: Release) async throws -> Installation {
        let repository = release.repository, version = release.version, currentManifest = release.currentManifest
        let releaseBase = "https://github.com/\(repository)/releases/download/\(version)/"
        guard let mainScript = try await download(releaseBase + "main.js", maximumBytes: VaultStore.maximumPluginScriptBytes, isOptional: false),
              let releaseManifestData = try await download(releaseBase + "manifest.json", maximumBytes: CommunityPluginManifest.maximumManifestBytes, isOptional: false) else {
            throw GraphiteError.unavailable("Release \(version) of “\(currentManifest.name)” is missing main.js or manifest.json.")
        }
        let styles = try await download(releaseBase + "styles.css", maximumBytes: VaultStore.maximumPluginStylesBytes, isOptional: true)
        let releaseManifest = try CommunityPluginManifest(manifestData: releaseManifestData)
        guard releaseManifest.identifier == currentManifest.identifier else {
            throw GraphiteError.invalidFile("Release \(version) is for “\(releaseManifest.identifier)”, not “\(currentManifest.identifier)”.")
        }
        let folder = try await installationFolder(for: releaseManifest.identifier)
        try await write(mainScript, to: folder.appending("main.js"))
        try await write(releaseManifestData, to: folder.appending("manifest.json"))
        let stylesPath = try folder.appending("styles.css")
        let hasOldStyles = try await store.fileExists(stylesPath)
        if let styles {
            try await write(styles, to: stylesPath)
        } else if hasOldStyles {
            // An update whose release has no styles drops the old release's.
            _ = try await store.delete(stylesPath, method: .permanent)
        }
        return Installation(manifest: releaseManifest, folder: folder, isOlderReleaseForCompatibility: release.isOlderReleaseForCompatibility)
    }

    /// The folder that holds the plugin already, whatever its name: a plugin put there by hand keeps its settings and is
    /// not installed a second time. Of several, the one that runs.
    private func installationFolder(for identifier: String) async throws -> VaultPath {
        let installedPlugins = try await store.installedCommunityPlugins().plugins
        if let installedPlugin = installedPlugins.first(where: { plugin in plugin.id == identifier }) { return installedPlugin.folder }
        return try VaultPath(CommunityPluginList.pluginsFolderPath).appending(identifier)
    }

    /// The newest plugin version in versions.json (`{"1.2.0": "0.15.0", …}`, plugin version
    /// to the oldest Obsidian it needs) that the provided API satisfies.
    static func newestCompatibleVersion(versionsData: Data, providedApiVersion: String) -> String? {
        guard let versions = try? JSONSerialization.jsonObject(with: versionsData) as? [String: Any] else { return nil }
        return versions.compactMap { pluginVersion, requiredVersion -> String? in
            guard let requiredVersion = requiredVersion as? String,
                  ObsidianVersionNumber.compare(requiredVersion, providedApiVersion) != .orderedDescending else { return nil }
            return pluginVersion
        }.max { firstVersion, secondVersion in
            // Versions written differently that compare the same ("1.2" and "1.2.0") are
            // ordered by their text, so the same file always picks the same release.
            let order = ObsidianVersionNumber.compare(firstVersion, secondVersion)
            return order == .orderedSame ? firstVersion < secondVersion : order == .orderedAscending
        }
    }

    /// Replaces whatever is there now, as an update does.
    private func write(_ data: Data, to path: VaultPath) async throws {
        try await store.createDirectory(path.parent)
        let expectation: WriteExpectation
        let isReplacingFile = try await store.fileExists(path)
        if isReplacingFile {
            expectation = .revision(try await store.read(path).revision)
        } else {
            expectation = .absent
        }
        _ = try await store.save(data, at: path, expecting: expectation)
    }

    /// The bytes at `address`; nil for a missing optional file.
    func download(_ address: String, maximumBytes: Int, isOptional: Bool) async throws -> Data? {
        guard let url = URL(string: address) else { throw GraphiteError.invalidPath(address) }
        let (data, response) = try await session.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse else { throw GraphiteError.unavailable("GitHub did not answer over HTTP.") }
        if httpResponse.statusCode == 404, isOptional { return nil }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw GraphiteError.unavailable("Downloading \(url.lastPathComponent) failed (HTTP \(httpResponse.statusCode)).")
        }
        guard data.count <= maximumBytes else { throw GraphiteError.oversized("\(url.lastPathComponent) is larger than Graphite accepts for a plugin.") }
        return data
    }
}
