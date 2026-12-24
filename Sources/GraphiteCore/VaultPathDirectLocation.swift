/**
 * File: VaultPathDirectLocation.swift
 * -----------------------------------
 * Layer: Core
 * Description: Where a vault path lies when no symbolic link is on the way, found with one question to the file system for
 *              each of its components.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

extension VaultPath {
    /// The location `url(in:)` answers when none of this path's components is a symbolic link, which is nearly every
    /// file of nearly every vault; nil when one is, or when the file system does not say, and then `url(in:)` walks the
    /// path. Everything Graphite reads, writes, lists for a plugin or checks for conflicts asks for its location first,
    /// and the walk puts five questions to the file system for each component where one is enough.
    ///
    /// - Parameter base: The vault's folder with its own symbolic links resolved.
    func locationWithoutSymbolicLinks(inResolved base: URL) -> URL? {
        // A vault at the volume's root has no "/" of its own before the first component; the walk answers for it.
        guard !rawValue.isEmpty, base.path != "/" else { return nil }
        let fileLocation = base.appending(path: rawValue, directoryHint: .notDirectory)
        switch Self.itemKind(at: fileLocation, checkingLastComponents: Self.components(of: rawValue).count) {
        case .folder: return base.appending(path: rawValue, directoryHint: .isDirectory)
        case .fileOrMissing: return fileLocation
        case .behindSymbolicLinkOrUnknown: return nil
        }
    }

    private enum ItemKind { case folder, fileOrMissing, behindSymbolicLinkOrUnknown }

    /// What is at `location`, whose last `componentCount` components are looked at one after another without following a link.
    private static func itemKind(at location: URL, checkingLastComponents componentCount: Int) -> ItemKind {
        location.withUnsafeFileSystemRepresentation { representation in
            guard let representation else { return .behindSymbolicLinkOrUnknown }
            let length = strlen(representation)
            return withUnsafeTemporaryAllocation(of: CChar.self, capacity: length + 1) { path in
                guard let pathStart = path.baseAddress else { return .behindSymbolicLinkOrUnknown }
                pathStart.initialize(from: representation, count: length + 1)
                return itemKind(at: path, checkingLastComponents: componentCount)
            }
        }
    }

    /// - Parameter path: The path's bytes and the zero that ends them. Each separator is a zero while the part before it is looked at.
    private static func itemKind(at path: UnsafeMutableBufferPointer<CChar>, checkingLastComponents componentCount: Int) -> ItemKind {
        let separator = CChar(UInt8(ascii: "/"))
        // Where each component that is looked at ends: the last separators but one more, which is the base's end, and the path's end.
        let separatorPositions = path.indices.filter { position in path[position] == separator }.suffix(componentCount)
        guard separatorPositions.count == componentCount, let pathStart = path.baseAddress else { return .behindSymbolicLinkOrUnknown }
        var fileStatus = stat()
        for componentEnd in separatorPositions.dropFirst() + [path.count - 1] {
            let byteAfterComponent = path[componentEnd]
            path[componentEnd] = 0
            guard lstat(pathStart, &fileStatus) == 0 else {
                // What a missing folder would hold is missing too.
                return errno == ENOENT ? .fileOrMissing : .behindSymbolicLinkOrUnknown
            }
            path[componentEnd] = byteAfterComponent
            if fileStatus.st_mode & S_IFMT == S_IFLNK { return .behindSymbolicLinkOrUnknown }
        }
        return fileStatus.st_mode & S_IFMT == S_IFDIR ? .folder : .fileOrMissing
    }
}
