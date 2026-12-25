/**
 * File: FileWriteFingerprint.swift
 * --------------------------------
 * Layer: Core
 * Description: What a write left at a file, to tell whether the file has been written since.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Foundation

/// What a write left at a file, read from its metadata without its contents: the file's
/// identifier, size and modification time. Another app's write changes at least one of them;
/// a replacement gives the file a new identifier.
public struct FileWriteFingerprint: Equatable, Sendable {
    let deviceIdentifier: Int64
    let fileIdentifier: UInt64
    let size: Int64
    let modificationSeconds: Int
    let modificationNanoseconds: Int

    /// The fingerprint of the file at `url` as it is now, or nil when nothing is there.
    public static func read(_ url: URL) -> FileWriteFingerprint? {
        var status = stat()
        guard stat(url.path, &status) == 0 else { return nil }
        return FileWriteFingerprint(deviceIdentifier: Int64(status.st_dev), fileIdentifier: UInt64(status.st_ino), size: Int64(status.st_size),
                                    modificationSeconds: Int(status.st_mtimespec.tv_sec), modificationNanoseconds: Int(status.st_mtimespec.tv_nsec))
    }

    /// What `holdsWhatIsExpected` found once all of the file has been read, and read again if it changed meanwhile: a program
    /// that coordinates nothing, as git, can write it then, and a large PDF takes a moment to read.
    static func staysTheSame(at url: URL, whileReading holdsWhatIsExpected: (_ url: URL) throws -> Bool) throws -> Bool {
        var fileRead: FileWriteFingerprint?
        repeat {
            fileRead = read(url)
            guard try holdsWhatIsExpected(url) else { return false }
        } while fileRead != read(url)
        return true
    }
}
