import Foundation

/// Where a vault folder is, kept in a form that survives relaunches and app updates.
public struct VaultLocation: Codable, Hashable, Sendable {
    public enum Anchor: Codable, Hashable, Sendable {
        /// A folder the user picked, kept as bookmark data so access can be restored.
        case bookmark(Data)
        /// The app's own Documents folder, which Files shows as "On My iPad › Graphite".
        case applicationDocuments
        /// The Documents folder of the app's iCloud container, which Files and Finder show as
        /// "iCloud Drive › Graphite". Kept by path rather than by bookmark, so each device finds
        /// the vault in its own copy of the container.
        case applicationICloudDocuments
    }

    public var anchor: Anchor
    /// The vault folder inside the anchor folder; empty when the anchor is the vault itself.
    public var relativePath: String

    public init(anchor: Anchor, relativePath: String = "") {
        self.anchor = anchor
        self.relativePath = relativePath
    }
}

/// A vault Graphite has opened before, listed in the vault switcher.
public struct KnownVault: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    /// The folder's name, refreshed each time the vault opens.
    public var name: String
    public var location: VaultLocation
    /// Where the folder was last found, to recognize the same folder when it is picked again.
    public var lastKnownPath: String
    public var lastOpenedDate: Date
    /// The document that was open when the user last left this vault, reopened on return.
    public var lastOpenedDocument: VaultPath?
    /// Which folder it was when it last opened, so the vault is known again wherever the folder was moved. Nil when unknown.
    public var folderIdentity: VaultFolderIdentity?
}

/// The vaults in the vault switcher, like Obsidian's vault list. Only this list is stored
/// by Graphite; the vaults are ordinary folders, and removing an entry never touches them.
public struct VaultList: Codable, Equatable, Sendable {
    public private(set) var vaults: [KnownVault] = []
    /// Vaults a new one was made in the place of, whose folder was not found elsewhere. They are not listed; opening
    /// such a folder lists its vault again, with all Graphite keeps under its identifier. Nil when there are none.
    public private(set) var vaultsThatGaveWay: [KnownVault]?

    public init() {}

    /// Alphabetical, so each vault keeps its place in menus.
    public var sortedByName: [KnownVault] {
        vaults.sorted { leftVault, rightVault in leftVault.name.localizedStandardCompare(rightVault.name) == .orderedAscending }
    }

    public var mostRecentlyOpened: KnownVault? {
        vaults.max { leftVault, rightVault in leftVault.lastOpenedDate < rightVault.lastOpenedDate }
    }

    public func vault(withIdentifier identifier: UUID) -> KnownVault? {
        vaults.first { vault in vault.id == identifier }
    }

    /// The identifier `recordOpening` would return for these arguments, without recording
    /// anything; nil for a vault not in the list yet.
    public func existingIdentifier(identifier: UUID? = nil, location: VaultLocation, path: String, folderIdentity: VaultFolderIdentity? = nil) -> UUID? {
        let knownVaults = vaults + (vaultsThatGaveWay ?? [])
        let vaultOfFolder = folderIdentity.flatMap { folderIdentity in knownVaults.first { vault in vault.folderIdentity == folderIdentity } }
        if let identifier, let namedVault = knownVaults.first(where: { vault in vault.id == identifier }) {
            // Another vault's folder was put where this one's was, which this one's bookmark then leads to.
            guard let vaultOfFolder, Self.isAnotherFolder(namedVault, than: folderIdentity) else { return identifier }
            return vaultOfFolder.id
        }
        // The very folder comes before whichever vault was last seen at its place.
        return vaultOfFolder?.id ?? vaults.first { vault in vault.lastKnownPath == path || vault.location == location }?.id
    }

    /// Whether `vault` is known to be another folder than the one of `folderIdentity`, not only not known to be the same.
    private static func isAnotherFolder(_ vault: KnownVault, than folderIdentity: VaultFolderIdentity?) -> Bool {
        guard let folderIdentity, let identityOfVault = vault.folderIdentity else { return false }
        return identityOfVault != folderIdentity
    }

    /// Records that a vault was opened and returns its identifier. `identifier` names a
    /// vault already in the list, unless the folder is another known vault's; otherwise the same folder picked again
    /// (matched by `folderIdentity`, then by `path`) updates its existing entry instead of adding a duplicate.
    @discardableResult
    public mutating func recordOpening(identifier: UUID? = nil, name: String, location: VaultLocation, path: String,
                                       folderIdentity: VaultFolderIdentity? = nil, at date: Date) -> UUID {
        let existingIdentifier = existingIdentifier(identifier: identifier, location: location, path: path, folderIdentity: folderIdentity)
        if let returningVault = vaultsThatGaveWay?.first(where: { vault in vault.id == existingIdentifier }) {
            vaultsThatGaveWay?.removeAll { vault in vault.id == returningVault.id }
            if vaultsThatGaveWay?.isEmpty == true { vaultsThatGaveWay = nil }
            vaults.append(returningVault)
        }
        guard let existingIndex = vaults.firstIndex(where: { vault in vault.id == existingIdentifier }) else {
            let vault = KnownVault(id: identifier ?? UUID(), name: name, location: location, lastKnownPath: path, lastOpenedDate: date,
                                   lastOpenedDocument: nil, folderIdentity: folderIdentity)
            vaults.append(vault)
            return vault.id
        }
        let openedIdentifier = vaults[existingIndex].id
        vaults[existingIndex].name = name
        vaults[existingIndex].location = location
        vaults[existingIndex].lastKnownPath = path
        vaults[existingIndex].lastOpenedDate = date
        vaults[existingIndex].folderIdentity = folderIdentity
        // Its folder is where another vault was: that one is looked for by its own folder from now on. One whose folder is
        // not known may be this folder, opened by an earlier build, and stays listed with what is kept for it.
        for vault in vaults where vault.id != openedIdentifier && (vault.lastKnownPath == path || vault.location == location)
            && Self.isAnotherFolder(vault, than: folderIdentity) {
            giveWay(vault)
        }
        return openedIdentifier
    }

    /// The vaults a new folder at `path` would be taken for. Capitals are ignored, as most disks do.
    public func vaults(lastSeenAt path: String, or location: VaultLocation) -> [KnownVault] {
        vaults.filter { vault in vault.lastKnownPath.caseInsensitiveCompare(path) == .orderedSame || vault.location == location }
    }

    /// `vault`'s folder was found at `path`, as a new vault is made at its old place: its entry goes on there.
    public mutating func follow(_ vault: KnownVault, to location: VaultLocation, path: String, folderIdentity: VaultFolderIdentity?) {
        guard let vaultIndex = vaults.firstIndex(where: { listedVault in listedVault.id == vault.id }) else { return }
        // Listed there already, under an identifier of its own.
        guard !vaults.contains(where: { otherVault in otherVault.id != vault.id && otherVault.lastKnownPath == path }) else {
            return giveWay(vault, folderIdentity: folderIdentity)
        }
        vaults[vaultIndex].name = (path as NSString).lastPathComponent
        vaults[vaultIndex].location = location
        vaults[vaultIndex].lastKnownPath = path
        vaults[vaultIndex].folderIdentity = folderIdentity
    }

    /// Takes `vault` off the list for a new one made at its place, and remembers it in case its folder is opened again.
    /// - Parameter folderIdentity: Which folder it is, when that was only found now.
    public mutating func giveWay(_ vault: KnownVault, folderIdentity: VaultFolderIdentity? = nil) {
        guard let vaultIndex = vaults.firstIndex(where: { listedVault in listedVault.id == vault.id }) else { return }
        var vaultGivingWay = vaults.remove(at: vaultIndex)
        vaultGivingWay.folderIdentity = folderIdentity ?? vaultGivingWay.folderIdentity
        vaultsThatGaveWay = (vaultsThatGaveWay ?? []) + [vaultGivingWay]
    }

    public mutating func setLastOpenedDocument(_ document: VaultPath?, inVault identifier: UUID) {
        guard let vaultIndex = vaults.firstIndex(where: { vault in vault.id == identifier }) else { return }
        vaults[vaultIndex].lastOpenedDocument = document
    }

    /// Forgets a vault. Its folder and files are left exactly as they are.
    public mutating func remove(_ identifier: UUID) {
        vaults.removeAll { vault in vault.id == identifier }
    }

    /// The name for a new vault folder, or an error explaining why it cannot be used.
    public static func validatedFolderName(_ proposedName: String) throws -> String {
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw GraphiteError.invalidFile("Enter a name for the vault.") }
        guard !name.hasPrefix(".") else { throw GraphiteError.invalidFile("A vault name can't start with a period, because the folder would be hidden.") }
        // The same characters Graphite refuses in any file or folder name inside the vault,
        // since the vault folder syncs to the same platforms.
        guard name.rangeOfCharacter(from: FileNameRules.forbiddenCharacters) == nil, name.rangeOfCharacter(from: FileNameRules.controlCharacters) == nil else {
            throw GraphiteError.invalidFile("A vault name can't contain line breaks or any of these characters: / \\ : * ? \" < > |")
        }
        return name
    }

    /// Where a vault's folder is, in words: the enclosing folder rather than a system path.
    /// `deviceName` is "iPad", "iPhone", or "Mac"; `applicationName` names Graphite's own folder.
    public static func readableLocation(of vault: KnownVault, deviceName: String, applicationName: String = "Graphite") -> String {
        let enclosingFolders = vault.location.relativePath.split(separator: "/").dropLast().map(String.init)
        switch vault.location.anchor {
        case .applicationDocuments:
            return (["On My \(deviceName)", applicationName] + enclosingFolders).joined(separator: " › ")
        case .applicationICloudDocuments:
            return (["iCloud Drive", applicationName] + enclosingFolders).joined(separator: " › ")
        case .bookmark:
            return readableLocation(ofBookmarkedFolderAt: vault.lastKnownPath, deviceName: deviceName, applicationName: applicationName)
        }
    }

    /// The names iCloud Drive shows for app folders whose identifier says something else.
    private static let iCloudFolderNames = ["iCloud~md~obsidian": "Obsidian", "iCloud~com~graphite~study": "Graphite"]

    private static func readableLocation(ofBookmarkedFolderAt lastKnownPath: String, deviceName: String, applicationName: String) -> String {
        let enclosingPath = (lastKnownPath as NSString).deletingLastPathComponent
        let components = enclosingPath.split(separator: "/").map(String.init)
        if let mobileDocumentsIndex = components.firstIndex(of: "Mobile Documents"), mobileDocumentsIndex + 1 < components.count {
            // iCloud Drive keeps each app's folder as "iCloud~identifier/Documents".
            let container = components[mobileDocumentsIndex + 1]
            var names = ["iCloud Drive"]
            var remainder = Array(components[(mobileDocumentsIndex + 2)...])
            if container != "com~apple~CloudDocs" {
                names.append(Self.iCloudFolderNames[container] ?? String(container.split(separator: "~").last ?? Substring(container)))
                if remainder.first == "Documents" { remainder.removeFirst() }
            }
            return (names + remainder).joined(separator: " › ")
        }
        if let storageIndex = components.firstIndex(of: "File Provider Storage") {
            // On My iPad and third-party providers (Working Copy, Dropbox) all keep files in a
            // "File Provider Storage" folder of a shared container named by a random identifier,
            // so the path cannot tell which one Files shows; "Files" is true for all of them.
            return (["Files"] + components[(storageIndex + 1)...]).joined(separator: " › ")
        }
        if let applicationIndex = components.firstIndex(of: "Application"), applicationIndex + 2 < components.count, components[applicationIndex + 2] == "Documents" {
            return (["On My \(deviceName)", applicationName] + components[(applicationIndex + 3)...]).joined(separator: " › ")
        }
        return (enclosingPath as NSString).abbreviatingWithTildeInPath
    }
}
