/**
 * File: VaultStoreListing.swift
 * -----------------------------
 * Layer: Core
 * Description: Listing the vault's folders off the store's actor, and what can be asked about them
 *              without a listing: one item, a folder's date, the settings files' dates.
 *
 * Authors: Bahey Shalash
 * Version: 0.31
 * Date: 30/12/2026
 */

import Foundation
import Synchronization

/// A settings file's date and size, as `VaultStore.settingsFilesRevision` compares them.
public struct SettingsFileStamp: Equatable, Sendable {
    public let modified: Date?
    public let size: Int?
}

/// Listing the vault's folders, and what can be asked about them without listing them.
extension VaultStore {
    /// How many folders have been listed through `children(of:sortedBy:)`, so a test can count
    /// that a change makes no more listings than it must.
    public nonisolated var directoryListingCount: Int { directoryListings.withLock { count in count } }

    /// Lists a folder, sorted. Not isolated to the actor, and it runs off the caller's: a root of
    /// 24,712 files takes one metadata read each and about 360,000 name comparisons, and reads
    /// and saves on this actor must not wait for that.
    public nonisolated func children(of directory: VaultPath, sortedBy sortOrder: FileSortOrder = .alphabetical) async throws -> [VaultEntry] {
        directoryListings.withLock { count in count += 1 }
        return try listedChildren(of: directory, sortedBy: sortOrder)
    }

    nonisolated func listedChildren(of directory: VaultPath, sortedBy sortOrder: FileSortOrder = .alphabetical) throws -> [VaultEntry] {
        try VaultFolderReader.children(of: directory, in: root, sortedBy: sortOrder)
    }

    /// What a folder's listing shows for each of these items, nil for one it would not show:
    /// gone, hidden, a symbolic link or a special file. One metadata read per item and no listing.
    /// On a volume that ignores capitals an item is found under the name it had before a rename of
    /// capitals too: only the name it is stored under is shown.
    public nonisolated func entries(at paths: Set<VaultPath>) async -> [VaultPath: VaultEntry?] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey,
                                         .nameKey]
        var entries: [VaultPath: VaultEntry?] = [:]
        for path in paths {
            // Not through `url(in:)`, which follows a link to what it leads to: a listing leaves
            // the link itself out.
            guard !path.isHidden, (try? path.url(in: root)) != nil, // Outside the vault: not listed.
                  let values = try? root.appendingPathComponent(path.rawValue).resourceValues(forKeys: keys), // Gone: not listed.
                  values.isSymbolicLink != true, values.isDirectory == true || values.isRegularFile == true,
                  WikiLinkResolver.comparisonKey(values.name ?? path.name) == WikiLinkResolver.comparisonKey(path.name) else {
                entries.updateValue(nil, forKey: path)
                continue
            }
            entries.updateValue(VaultEntry(path: path, isDirectory: values.isDirectory == true, size: values.fileSize ?? 0,
                                           modified: values.contentModificationDate ?? .distantPast, created: values.creationDate), forKey: path)
        }
        return entries
    }

    /// The earlier names of items stored under other capitals now, each with the item's name as it is: another app renamed
    /// `note.md` to `Note.md`, and on a volume that ignores capitals both lead to it. `paths` are looked at with the folders
    /// they are in, `changedItems` are the names the items may have now.
    public nonisolated func namesBeforeCapitalsChanged(among paths: Set<VaultPath>, to changedItems: Set<VaultPath>) async -> [VaultPath: VaultPath] {
        let changedItemsByName = Dictionary(grouping: changedItems) { item in item.rawValue.lowercased() }
        var newNames: [VaultPath: VaultPath] = [:]
        for path in paths {
            var earlierName = path
            while !earlierName.rawValue.isEmpty {
                for item in changedItemsByName[earlierName.rawValue.lowercased()] ?? [] where item != earlierName && newNames[earlierName] == nil {
                    let values = try? root.appendingPathComponent(earlierName.rawValue).resourceValues(forKeys: [.nameKey]) // Gone: another item.
                    guard let storedName = values?.name.map(WikiLinkResolver.comparisonKey),
                          storedName == WikiLinkResolver.comparisonKey(item.name),
                          storedName != WikiLinkResolver.comparisonKey(earlierName.name) else { continue }
                    newNames[earlierName] = item
                }
                earlierName = earlierName.parent
            }
        }
        return newNames
    }

    /// The names as they are stored of those of `paths`, and of the folders they are in, that another app gave other
    /// capitals. One look at each name, and nothing is listed.
    public nonisolated func namesInOtherCapitals(than paths: Set<VaultPath>) async -> Set<VaultPath> {
        var storedNames: Set<VaultPath> = []
        for path in paths {
            var item = path
            while !item.rawValue.isEmpty {
                let values = try? root.appendingPathComponent(item.rawValue).resourceValues(forKeys: [.nameKey]) // Gone: nothing to follow.
                if let name = values?.name, WikiLinkResolver.comparisonKey(name) != WikiLinkResolver.comparisonKey(item.name),
                   name.caseInsensitiveCompare(item.name) == .orderedSame, let renamedItem = try? item.parent.appending(name) { // As above.
                    storedNames.insert(renamedItem)
                }
                item = item.parent
            }
        }
        return storedNames
    }

    /// Refuses a folder that cannot be listed, as one removed or no longer permitted, without
    /// reading what is in it: a vault switch asks this before it closes the open vault.
    public nonisolated func checkFolderCanBeListed() async throws {
        guard let directory = opendir(root.path) else {
            let openingFailure = errno
            switch openingFailure {
            case EACCES, EPERM: throw CocoaError(.fileReadNoPermission, userInfo: [NSURLErrorKey: root])
            case ENOENT, ENOTDIR: throw CocoaError(.fileReadNoSuchFile, userInfo: [NSURLErrorKey: root])
            default: throw POSIXError(POSIXErrorCode(rawValue: openingFailure) ?? .EIO)
            }
        }
        closedir(directory)
    }

    /// When a folder's list of names last changed: a file added, removed or renamed in it moves
    /// this date, a file edited in place does not. Nil when the folder cannot be asked.
    public nonisolated func listingDate(of folder: VaultPath) async -> Date? {
        guard let location = try? folder.url(in: root) else { return nil } // Outside the vault: nothing to ask.
        return try? location.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate // Unknown: the caller lists.
    }

    /// The settings files a window keeps read while it is open.
    static let settingsFilePaths = [applicationConfigurationPath, ObsidianAppearance.configurationPath, BookmarkList.configurationPath,
                                    DailyNoteSettings.configurationPath, HotkeyFile.configurationPath, TemplateSettings.configurationPath,
                                    CalendarSettings.configurationPath] + propertySettingsFilePaths

    /// Those of them with the vault's property types, choices and sets. They are read where they are shown, not with the rest.
    public static let propertySettingsFilePaths = [propertyTypesPath, PropertyChoiceList.configurationPath, PropertySetList.configurationPath]

    /// Whether `location` is one of them, in whichever vault.
    public nonisolated static func isSettingsFile(_ location: URL) -> Bool {
        location.deletingLastPathComponent().lastPathComponent == ".obsidian"
            && settingsFilePaths.contains(".obsidian/" + location.lastPathComponent)
    }

    /// The date and size of each settings file a window reads when it comes back to the front,
    /// so that it reads them again only when one moved. Asked of the file system alone: a file
    /// iCloud has evicted is not downloaded. `workspace.json`, which Obsidian rewrites all the
    /// time, is not among them.
    public nonisolated func settingsFilesRevision() async -> [String: SettingsFileStamp] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        var revision: [String: SettingsFileStamp] = [:]
        for settingsFilePath in Self.settingsFilePaths {
            guard let values = try? root.appendingPathComponent(settingsFilePath).resourceValues(forKeys: keys) else { continue } // Not there: no stamp.
            revision[settingsFilePath] = SettingsFileStamp(modified: values.contentModificationDate, size: values.fileSize)
        }
        return revision
    }
}
