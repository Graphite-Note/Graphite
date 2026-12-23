import Foundation
import Observation
import GraphiteCore
import GraphiteApple
#if canImport(UIKit)
import UIKit
#endif

/// The vaults this device knows, saved in the app's preferences. Only where each folder
/// is and what was last open are stored; the vaults stay ordinary folders.
@MainActor @Observable
final class VaultLibrary {
    private static let storageKey = "GraphiteKnownVaults"
    /// The vaults that gave way to a new one (`VaultList.vaultsThatGaveWay`), apart from the list: an earlier build writes
    /// the list anew without what it does not know, and going back to one would have forgotten them.
    static let vaultsThatGaveWayKey = "GraphiteVaultsThatGaveWay"
    /// Graphite remembered a single vault before it had a vault list.
    private static let singleVaultBookmarkKey = "GraphiteVaultBookmark"
    /// A stored list this build could not read at all, kept rather than written over.
    static let unreadableListKey = "GraphiteKnownVaults.unreadable"
    private let defaults: UserDefaults
    /// The keys `VaultList` has its entries under: the listed vaults, and those that gave way to a new one.
    private static let entryKeys = ["vaults", entryKeyOfVaultsThatGaveWay]
    private static let entryKeyOfVaultsThatGaveWay = "vaultsThatGaveWay"
    /// Stored entries this build cannot decode, by their key, such as a vault saved by a newer build with
    /// a kind of location this one does not know. They are written back unchanged.
    @ObservationIgnored private var unreadableEntries: [String: [Any]] = [:]

    private(set) var list: VaultList {
        didSet { if list != oldValue { saveList() } }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        list = VaultList()
        if let storedList = defaults.data(forKey: Self.storageKey) { loadList(from: storedList) }
        adoptSingleVaultBookmark()
    }

    var vaults: [KnownVault] { list.sortedByName }

    func vault(withIdentifier identifier: UUID) -> KnownVault? { list.vault(withIdentifier: identifier) }

    @discardableResult
    func recordOpening(identifier: UUID?, root: URL, location: VaultLocation, folderIdentity: VaultFolderIdentity? = nil) -> UUID {
        list.recordOpening(identifier: identifier, name: root.lastPathComponent, location: location, path: Self.comparablePath(of: root),
                           folderIdentity: folderIdentity, at: .now)
    }

    /// The identifier the vault at `root` has or will have in the list.
    func existingIdentifier(identifier: UUID?, root: URL, location: VaultLocation, folderIdentity: VaultFolderIdentity?) -> UUID? {
        list.existingIdentifier(identifier: identifier, location: location, path: Self.comparablePath(of: root), folderIdentity: folderIdentity)
    }

    /// Makes the empty folder of a new vault, which begins with nothing kept for an older vault last seen at that place:
    /// the older one's entry follows its folder to where it was moved, or gives way when that is not found. A folder
    /// found at such a place is still taken for the older vault, as after a restore from a backup.
    func makeNewVaultFolder(named name: String, in parentFolder: URL?, applicationICloudDocumentsFolder: URL?) async throws -> VaultLocation {
        let place = try VaultLocator.placeOfNewVault(named: name, in: parentFolder, applicationICloudDocumentsFolder: applicationICloudDocumentsFolder)
        // The folder's own path would not be told apart from its enclosing folder's links, as it is not there yet.
        let path = Self.comparablePath(of: place.enclosingFolder) + "/" + place.name
        let olderVaults = list.vaults(lastSeenAt: path, or: place.location)
        var movedFolders: [UUID: MovedVaultFolder] = [:]
        if !olderVaults.isEmpty {
            // Asked before the new folder is there, which their bookmarks would lead to.
            movedFolders = await Task.detached(priority: .userInitiated) {
                olderVaults.reduce(into: [:]) { folders, vault in
                    folders[vault.id] = VaultLocator.movedFolder(of: vault.location, applicationICloudDocumentsFolder: applicationICloudDocumentsFolder)
                }
            }.value
        }
        let location = try VaultLocator.createVaultFolder(named: name, in: parentFolder, applicationICloudDocumentsFolder: applicationICloudDocumentsFolder)
        // One another window opened meanwhile was found at its new place there.
        for vault in olderVaults where self.vault(withIdentifier: vault.id)?.lastKnownPath == vault.lastKnownPath {
            let movedFolder = movedFolders[vault.id]
            if let movedFolder, let newLocation = movedFolder.location {
                list.follow(vault, to: newLocation, path: Self.comparablePath(of: movedFolder.root), folderIdentity: movedFolder.identity)
            } else {
                list.giveWay(vault, folderIdentity: movedFolder?.identity)
            }
        }
        return location
    }

    func setLastOpenedDocument(_ document: VaultPath?, inVault identifier: UUID) {
        list.setLastOpenedDocument(document, inVault: identifier)
    }

    func remove(_ identifier: UUID) { list.remove(identifier) }

    /// Where the vault's folder is, in the Files app's words, such as "iCloud Drive › Obsidian".
    func readableLocation(of vault: KnownVault) -> String {
        #if canImport(UIKit)
        VaultList.readableLocation(of: vault, deviceName: UIDevice.current.model)
        #else
        VaultList.readableLocation(of: vault, deviceName: "Mac")
        #endif
    }

    /// The same folder can be reported with or without iOS's `/private` prefix.
    private static func comparablePath(of folder: URL) -> String {
        folder.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// Reads the stored list one entry at a time, so one entry this build cannot decode
    /// does not hide every other vault.
    private func loadList(from storedList: Data) {
        var storedObject = (try? JSONSerialization.jsonObject(with: storedList) as? [String: Any]) ?? [:] // Not JSON: no list, as below.
        if !(storedObject["vaults"] is [Any]) {
            // Kept under another key, so the next change to the list cannot destroy it.
            defaults.set(storedList, forKey: Self.unreadableListKey)
            storedObject = ["vaults": [Any]()]
        }
        storedObject[Self.entryKeyOfVaultsThatGaveWay] = defaults.data(forKey: Self.vaultsThatGaveWayKey).flatMap { storedEntries in
            try? JSONSerialization.jsonObject(with: storedEntries) as? [Any] // Unreadable: the listed vaults still are.
        }
        var readableObject = storedObject
        for key in Self.entryKeys {
            guard let storedEntries = storedObject[key] as? [Any] else { continue }
            var readableEntries: [Any] = []
            for entry in storedEntries {
                // `JSONSerialization` raises an exception, rather than throwing, for a value that
                // is not an object or array, so every entry is checked first.
                if JSONSerialization.isValidJSONObject(entry), let entryData = try? JSONSerialization.data(withJSONObject: entry),
                   (try? JSONDecoder().decode(KnownVault.self, from: entryData)) != nil {
                    readableEntries.append(entry)
                } else {
                    unreadableEntries[key, default: []].append(entry)
                }
            }
            readableObject[key] = readableEntries
        }
        guard let readableData = try? JSONSerialization.data(withJSONObject: readableObject),
              let readableList = try? JSONDecoder().decode(VaultList.self, from: readableData) else {
            defaults.set(storedList, forKey: Self.unreadableListKey)
            unreadableEntries = [:]
            return
        }
        list = readableList
    }

    private func saveList() {
        guard let encodedList = try? JSONEncoder().encode(list) else { return }
        guard !unreadableEntries.isEmpty || list.vaultsThatGaveWay != nil,
              var listObject = (try? JSONSerialization.jsonObject(with: encodedList)) as? [String: Any] else {
            defaults.removeObject(forKey: Self.vaultsThatGaveWayKey)
            defaults.set(encodedList, forKey: Self.storageKey)
            return
        }
        for (key, entries) in unreadableEntries { listObject[key] = (listObject[key] as? [Any] ?? []) + entries }
        let vaultsThatGaveWay = listObject.removeValue(forKey: Self.entryKeyOfVaultsThatGaveWay)
        guard let mergedList = try? JSONSerialization.data(withJSONObject: listObject) else { return }
        defaults.set(vaultsThatGaveWay.flatMap { entries in try? JSONSerialization.data(withJSONObject: entries) }, forKey: Self.vaultsThatGaveWayKey)
        defaults.set(mergedList, forKey: Self.storageKey)
    }

    /// Adds the vault a single-vault build remembered. Its bookmark is forgotten only once
    /// it resolves: an iCloud or external folder that is unavailable now is tried again at
    /// the next launch.
    private func adoptSingleVaultBookmark() {
        guard let bookmark = defaults.data(forKey: Self.singleVaultBookmarkKey) else { return }
        var isStale = false
        #if os(macOS)
        let resolvedFolder = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &isStale)
        #else
        let resolvedFolder = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &isStale)
        #endif
        guard let resolvedFolder else { return }
        defaults.removeObject(forKey: Self.singleVaultBookmarkKey)
        let location = VaultLocation(anchor: .bookmark(bookmark))
        let path = Self.comparablePath(of: resolvedFolder)
        guard !list.vaults.contains(where: { vault in vault.lastKnownPath == path || vault.location == location }) else { return }
        // Vaults listed while the bookmark could not be resolved were opened after this one,
        // so it is dated before them and does not replace the vault reopened at launch.
        let openedDate = list.vaults.map(\.lastOpenedDate).min().map { oldestDate in oldestDate.addingTimeInterval(-1) } ?? .now
        list.recordOpening(name: resolvedFolder.lastPathComponent, location: location, path: path, at: openedDate)
    }
}
