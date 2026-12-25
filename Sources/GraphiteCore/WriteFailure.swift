/**
 * File: WriteFailure.swift
 * ------------------------
 * Layer: Core
 * Description: A failed write told with the name of the file the person knows, and a refusal of the disk in words for a person.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import Foundation

/// An error whose description is for a developer, as a database's is, and which has words for a person when the disk refused.
public protocol DiskRefusalTelling: Error {
    /// Nil for a failure whose own description says more.
    var messageOfDiskRefusal: String? { get }
}

/// A file is written under a made-up name first (`AtomicFileWriter.replace`), and a full disk or a folder without write
/// rights is met there: the message then named “.9D555B9C-….tmp”, or no file at all where a POSIX call failed.
public enum WriteFailure {
    /// `error` for the file or folder at `location`, with the same kind of failure; any other error as it is. A copy that
    /// failed because what it is made of cannot be read names that item: the place it goes to takes files.
    static func naming(_ location: URL, _ error: any Error) -> any Error {
        let failure = error as NSError
        if let unreadableItem = unreadableItem(of: failure) {
            return CocoaError(.fileReadNoPermission, userInfo: [NSFilePathErrorKey: unreadableItem, NSUnderlyingErrorKey: failure])
        }
        guard let code = code(of: failure) else { return error }
        return CocoaError(code, userInfo: [NSFilePathErrorKey: location.path, NSURLErrorKey: location, NSUnderlyingErrorKey: failure])
    }

    /// Runs `write`, whose failure is told for the item at `location`.
    static func naming<Outcome>(_ location: URL, _ write: () throws -> Outcome) throws -> Outcome {
        do { return try write() } catch { throw naming(location, error) }
    }

    /// Runs `change`, a move or a deletion of the item called `name`. One refused because the item is locked or a folder is
    /// read-only is told with that name: a rename's failure is “Operation not permitted” alone.
    /// - Parameter participle: What could not be done, as “deleted”.
    static func ofChange<Outcome>(to name: String, participle: String, _ change: () throws -> Outcome) throws -> Outcome {
        do { return try change() } catch {
            guard let code = code(of: error as NSError), [.fileWriteNoPermission, .fileWriteVolumeReadOnly].contains(code) else { throw error }
            throw GraphiteError.unavailable("“\(name)” could not be \(participle): it is locked, or a folder it is in or goes to is read-only.")
        }
    }

    /// Why nothing could be written, as a sentence for a message that names several files; nil for any other failure.
    public static func reason(of error: any Error) -> String? {
        if let problem = error as? VaultFolderProblem { return problem.errorDescription }
        if let failure = error as? CocoaError, failure.code == .fileReadNoPermission, let path = failure.userInfo[NSFilePathErrorKey] as? String {
            return "You have no permission to read “\(URL(fileURLWithPath: path).lastPathComponent)”."
        }
        return switch code(of: error as NSError) {
        case .fileWriteOutOfSpace?: "There is not enough free space on the disk."
        case .fileWriteNoPermission?, .fileWriteVolumeReadOnly?: "The folder is locked or read-only."
        default: nil
        }
    }

    /// What a copy was made of, when that is what gave no permission. Foundation words it as a file that cannot be saved.
    private static func unreadableItem(of failure: NSError) -> String? {
        guard failure.domain == NSCocoaErrorDomain, let path = failure.userInfo["NSSourceFilePathErrorKey"] as? String,
              access(path, R_OK) != 0, errno == EACCES || errno == EPERM else { return nil }
        return path
    }

    private static func code(of failure: NSError) -> CocoaError.Code? {
        if failure.domain == NSCocoaErrorDomain {
            let code = CocoaError.Code(rawValue: failure.code)
            return [.fileWriteOutOfSpace, .fileWriteNoPermission, .fileWriteVolumeReadOnly, .fileWriteUnknown].contains(code) ? code : nil
        }
        guard failure.domain == NSPOSIXErrorDomain else { return nil }
        switch Int32(failure.code) {
        case ENOSPC, EDQUOT: return .fileWriteOutOfSpace
        case EACCES, EPERM: return .fileWriteNoPermission
        case EROFS: return .fileWriteVolumeReadOnly
        case EIO, EFBIG: return .fileWriteUnknown // A disk with a fault, or one that takes no file this large.
        default: return nil
        }
    }
}

extension VaultStore {
    /// What a failed save at `path` is told as. With the folder of an open file deleted or renamed elsewhere, the file is
    /// gone as when it alone was deleted: a conflict, whose edits can be kept in a copy. The system's own words name the
    /// staged file, which nobody has seen. With the whole vault away, thrown out or on a disk taken out, the file is no conflict:
    /// it may come back with the vault, and until then the saves are tried again.
    nonisolated func saveFailure(_ error: any Error, at path: VaultPath, expecting: WriteExpectation) -> any Error {
        guard (try? isThere(.root)) != false else { // One that cannot be looked for is not called gone.
            return error is GraphiteError ? error : VaultFolderProblem.isGoneForSaving(fileName: path.name)
        }
        guard (try? isThere(path.parent)) == false else { return error } // As above: the failure stays as it is.
        if case .revision = expecting { return GraphiteError.conflict }
        return VaultFolderProblem.innerFolderIsGoneForSaving(file: path)
    }
}
