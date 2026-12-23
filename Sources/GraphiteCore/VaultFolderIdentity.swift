/**
 * File: VaultFolderIdentity.swift
 * -------------------------------
 * Layer: Core
 * Description: Tells a vault's folder from any other, also after it was moved or renamed on its disk.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// Which folder a vault is, whatever its name and place: its number on its disk, the disk's identifier and the second
/// the folder was made in, as some disks give a number again once its folder is gone. A copy of the folder, or the
/// folder moved to another disk, has another identity.
public struct VaultFolderIdentity: Codable, Hashable, Sendable {
    let volume: String
    let fileNumber: UInt64
    let createdSecond: Int

    /// The identity of the folder at `folder`; nil when nothing is there, or on a disk without an identifier, as some servers
    /// are. Nil also in a snapshot of a disk, as Time Machine keeps them: the numbers there are those of the disk itself, and
    /// the vault as it was then is not the vault.
    public static func read(_ folder: URL) -> VaultFolderIdentity? {
        // A URL made here holds nothing remembered of an earlier folder at this path.
        let freshLocation = URL(fileURLWithPath: folder.path, isDirectory: true)
        var status = stat()
        var diskStatus = statfs()
        guard stat(freshLocation.path, &status) == 0, statfs(freshLocation.path, &diskStatus) == 0, diskStatus.f_flags & UInt32(MNT_SNAPSHOT) == 0,
              let disk = try? freshLocation.resourceValues(forKeys: [.volumeUUIDStringKey]), // Unknown disk: unknown folder.
              let volume = disk.volumeUUIDString else { return nil }
        return VaultFolderIdentity(volume: volume, fileNumber: UInt64(status.st_ino), createdSecond: Int(status.st_birthtimespec.tv_sec))
    }
}
