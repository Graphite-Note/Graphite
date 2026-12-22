/**
 * File: VaultFileAccess.swift
 * ---------------------------
 * Layer: Command Line
 * Description: Reads the names and contents of a vault's files with plain system calls, never starts a download, and
 *              tells a file that is in the cloud from one the system refuses to open.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// The system's word on why a file could not be opened, in the terms of a diagnostic.
extension UnknownFileContents {
    init(errorNumber: Int32) {
        switch errorNumber {
        // What reading a file that is only in the cloud answers once `CloudDownloads.refuse` has run.
        case EDEADLK: self = .inTheCloud
        case EPERM, EACCES: self = .permissionDenied
        default: self = .failed(POSIXErrorCode(rawValue: errorNumber) ?? .EIO)
        }
    }
}

enum CloudDownloads {
    /// Makes every read of a file that is only in iCloud fail in this process instead of downloading it. False when the
    /// system refuses the setting; `VaultFileAccess` then still never reads a file marked as being in the cloud.
    @discardableResult
    static func refuse() -> Bool {
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_OFF) == 0
    }
}

/// Plain reads, without `NSFileCoordinator`: a coordinated read is answered by the file provider, which may download the file.
struct VaultFileAccess: Sendable {
    enum ItemKind: Equatable, Sendable { case file, folder, other }

    struct ItemStatus: Equatable, Sendable {
        let kind: ItemKind
        let byteCount: Int
        let isInTheCloud: Bool
        /// The same for every path that leads to the item, so a folder reached twice is known.
        let identity: ItemIdentity
    }

    struct ItemIdentity: Hashable, Sendable {
        let device: Int32
        let fileNumber: UInt64
    }

    struct FolderEntry: Equatable, Sendable {
        let name: String
        /// Nil for a symbolic link and where the file system does not say: `status` tells.
        let kind: ItemKind?
    }

    /// Whether the system marks an item as being only in the cloud. Tests answer for files of their own.
    private let isMarkedAsCloudOnly: @Sendable (_ path: String, _ flags: UInt32) -> Bool

    init(isMarkedAsCloudOnly: @escaping @Sendable (_ path: String, _ flags: UInt32) -> Bool = { _, flags in flags & UInt32(SF_DATALESS) != 0 }) {
        self.isMarkedAsCloudOnly = isMarkedAsCloudOnly
    }

    /// The item at a location, following symbolic links.
    func status(at location: URL) -> Result<ItemStatus, UnknownFileContents> {
        let path = location.path(percentEncoded: false)
        var fileStatus = stat()
        guard stat(path, &fileStatus) == 0 else { return .failure(UnknownFileContents(errorNumber: errno)) }
        let kind: ItemKind = switch fileStatus.st_mode & S_IFMT {
        case S_IFREG: .file
        case S_IFDIR: .folder
        default: .other
        }
        return .success(ItemStatus(kind: kind, byteCount: Int(fileStatus.st_size), isInTheCloud: isMarkedAsCloudOnly(path, fileStatus.st_flags),
                                   identity: ItemIdentity(device: fileStatus.st_dev, fileNumber: fileStatus.st_ino)))
    }

    /// The names in a folder, in the order the file system gives them.
    func entries(ofFolderAt location: URL) -> Result<[FolderEntry], UnknownFileContents> {
        let path = location.path(percentEncoded: false)
        switch status(at: location) {
        case .success(let folder) where folder.isInTheCloud: return .failure(.inTheCloud)
        case .failure(let reason): return .failure(reason)
        case .success: break
        }
        guard let directory = opendir(path) else { return .failure(UnknownFileContents(errorNumber: errno)) }
        defer { closedir(directory) }
        var entries: [FolderEntry] = []
        while true {
            errno = 0
            guard let entry = readdir(directory) else { break }
            let name = withUnsafePointer(to: &entry.pointee.d_name) { namePointer in
                namePointer.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { characters in String(cString: characters) }
            }
            guard name != ".", name != ".." else { continue }
            let kind: ItemKind? = switch Int32(entry.pointee.d_type) {
            case DT_REG: .file
            case DT_DIR: .folder
            case DT_LNK, DT_UNKNOWN: nil
            default: .other
            }
            entries.append(FolderEntry(name: name, kind: kind))
        }
        // `readdir` ends a failed listing as it ends a finished one, but for the error it leaves.
        return errno == 0 ? .success(entries) : .failure(UnknownFileContents(errorNumber: errno))
    }

    func contents(ofFileAt location: URL, maximumBytes: Int) -> Result<Data, UnknownFileContents> {
        let file: ItemStatus
        switch status(at: location) {
        case .success(let status): file = status
        case .failure(let reason): return .failure(reason)
        }
        guard file.kind == .file else { return .failure(.failed(.EISDIR)) }
        guard !file.isInTheCloud else { return .failure(.inTheCloud) }
        guard file.byteCount <= maximumBytes else { return .failure(.tooLarge(maximumBytes: maximumBytes)) }
        let descriptor = open(location.path(percentEncoded: false), O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return .failure(UnknownFileContents(errorNumber: errno)) }
        defer { close(descriptor) }
        return Self.bytes(from: descriptor, expectedCount: file.byteCount, maximumBytes: maximumBytes)
    }

    /// Why the system does not let a file be opened; nil when it does.
    func refusal(toOpenFileAt location: URL) -> UnknownFileContents? {
        let descriptor = open(location.path(percentEncoded: false), O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return UnknownFileContents(errorNumber: errno) }
        close(descriptor)
        return nil
    }

    func text(ofFileAt location: URL, maximumBytes: Int) -> Result<String, UnknownFileContents> {
        contents(ofFileAt: location, maximumBytes: maximumBytes).flatMap { data in
            String(data: data, encoding: .utf8).map(Result.success) ?? .failure(.notText)
        }
    }

    private static func bytes(from descriptor: Int32, expectedCount: Int, maximumBytes: Int) -> Result<Data, UnknownFileContents> {
        // One byte more than expected, so a file that did not grow ends with the first empty read.
        var buffer = [UInt8](repeating: 0, count: max(expectedCount + 1, 4_096))
        var contents = Data(capacity: expectedCount)
        while true {
            let count = read(descriptor, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                return .failure(UnknownFileContents(errorNumber: errno))
            }
            if count == 0 { return .success(contents) }
            contents.append(contentsOf: buffer[..<count])
            guard contents.count <= maximumBytes else { return .failure(.tooLarge(maximumBytes: maximumBytes)) }
        }
    }
}
