/**
 * File: FileContentsOnDisk.swift
 * ------------------------------
 * Layer: Core
 * Description: Whether a file's contents are on this device, as the file system knows it, without a question to the file
 *              provider.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation

/// What the file system says of a file's contents. It is one system call per file, which no file provider hears of; the
/// provider itself takes 10 ms or more for each file on iOS 26.5, also in the app's own folder (simulators, 2026-12-29).
public enum FileContentsOnDisk {
    /// Whether the contents of the file at `location` are here for certain, so that reading it downloads nothing. False
    /// decides nothing: the provider has to be asked then.
    public static func areHere(at location: URL) -> Bool { areHere(fileStatus(of: location)) }

    /// Whether the file system marks the file at `location` as a placeholder without its contents.
    public static func isPlaceholder(at location: URL) -> Bool { fileStatus(of: location).map(isMarkedAsPlaceholder) ?? false }

    /// A regular file, not marked as a placeholder, with blocks on the disk. An empty file and a small compressed one have no
    /// blocks, and a link says nothing of its file.
    static func areHere(_ fileStatus: stat?) -> Bool {
        guard let fileStatus else { return false }
        return fileStatus.st_mode & S_IFMT == S_IFREG && !isMarkedAsPlaceholder(fileStatus) && fileStatus.st_blocks > 0
    }

    private static func isMarkedAsPlaceholder(_ fileStatus: stat) -> Bool { fileStatus.st_flags & UInt32(SF_DATALESS) != 0 }

    /// What the file system says of the item itself, not of what a link leads to; nil when it cannot say.
    private static func fileStatus(of location: URL) -> stat? {
        var fileStatus = stat()
        return lstat(location.path, &fileStatus) == 0 ? fileStatus : nil
    }
}
