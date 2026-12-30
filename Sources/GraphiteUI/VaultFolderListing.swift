/**
 * File: VaultFolderListing.swift
 * ------------------------------
 * Layer: UI
 * Description: Every visible folder of a vault, found without reading any file, and stopped when its task is.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

enum VaultFolderListing {
    /// Every visible folder under `root`, in the order Finder sorts names. Stops with `CancellationError` once
    /// the task running it is cancelled: a walk of a big vault on iCloud-backed storage takes seconds, and one
    /// nobody waits for any longer must not go on.
    ///
    /// Each folder's own list says which of its items are folders, so nothing is asked about a file: of the 34,000 items
    /// of a large vault, a few hundred are folders. `FileManager`'s walk makes a location for each and asks about it.
    nonisolated static func folders(in root: URL) throws -> [VaultPath] {
        var folders: [VaultPath] = []
        var folderPathsToRead = [""]
        while let folderPath = folderPathsToRead.popLast() {
            try Task.checkCancellation()
            let location = folderPath.isEmpty ? root : root.appendingPathComponent(folderPath, isDirectory: true)
            for name in try namesOfFolders(in: location) {
                let path = folderPath.isEmpty ? name : folderPath + "/" + name
                guard let folder = try? VaultPath(path) else { continue } // No vault holds an item of such a name.
                folders.append(folder)
                if !ClosedPackage.isAt(root.appendingPathComponent(path, isDirectory: true)) { folderPathsToRead.append(path) }
            }
        }
        return NaturalNameOrder.sorted(folders) { folder in folder.rawValue }
    }

    /// The names of the visible folders right inside the folder at `location`; none when it cannot be read. A link to a folder is none.
    private nonisolated static func namesOfFolders(in location: URL) throws -> [String] {
        guard let directory = opendir(location.path(percentEncoded: false)) else { return [] }
        defer { closedir(directory) }
        var names: [String] = []
        while let entry = readdir(directory) {
            try Task.checkCancellation()
            // Some file systems leave the kind out of the list: the item itself is asked below.
            guard [DT_DIR, DT_UNKNOWN].contains(Int32(entry.pointee.d_type)) else { continue }
            let name = withUnsafePointer(to: &entry.pointee.d_name) { namePointer in
                namePointer.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { characters in String(cString: characters) }
            }
            guard !name.hasPrefix(".") else { continue } // Hidden, and the folder itself and the one above.
            var status = stat()
            guard lstat(location.appendingPathComponent(name).path(percentEncoded: false), &status) == 0, status.st_mode & S_IFMT == S_IFDIR,
                  status.st_flags & UInt32(UF_HIDDEN) == 0 else { continue }
            names.append(name)
        }
        return names
    }
}
