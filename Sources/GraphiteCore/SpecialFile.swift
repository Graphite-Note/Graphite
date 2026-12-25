/**
 * File: SpecialFile.swift
 * -----------------------
 * Layer: Core
 * Description: Named pipes, sockets and devices: they have a name in a folder as files have, and nothing of Graphite may
 *              open, coordinate or copy one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Foundation

/// A named pipe, a socket or a device. Opening a pipe waits for the program at its other end, for ever as a rule, and so does
/// asking `NSFileCoordinator` for it: a “Pipe.md” in a vault held up every read and save of the vault behind it.
public enum SpecialFile {
    /// Whether one is at `location`. A symbolic link is followed to what it leads to, unless `followsLinks` is false.
    public static func isAt(_ location: URL, followsLinks: Bool = true) -> Bool {
        var status = stat()
        guard (followsLinks ? stat(location.path, &status) : lstat(location.path, &status)) == 0 else { return false } // Nothing there.
        return ![S_IFREG, S_IFDIR, S_IFLNK].contains(status.st_mode & S_IFMT)
    }

    /// Fails when one is at `location`, before anything waits for it.
    public static func refuse(_ location: URL) throws {
        guard isAt(location) else { return }
        throw GraphiteError.invalidFile("“\(location.lastPathComponent)” is not a file that can be opened: it is a named pipe, a socket or a device.")
    }
}
