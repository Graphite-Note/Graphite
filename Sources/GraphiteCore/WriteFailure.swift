/**
 * File: WriteFailure.swift
 * ------------------------
 * Layer: Core
 * Description: A failed write told with the name of the file the person knows.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// A file is written under a made-up name first (`AtomicFileWriter.replace`), and a full disk or a folder without write
/// rights is met there: the message then named “.9D555B9C-….tmp”, or no file at all where a POSIX call failed.
enum WriteFailure {
    /// `error` for the file or folder at `location`, with the same kind of failure; any other error as it is.
    static func naming(_ location: URL, _ error: any Error) -> any Error {
        let failure = error as NSError
        guard let code = code(of: failure) else { return error }
        return CocoaError(code, userInfo: [NSFilePathErrorKey: location.path, NSURLErrorKey: location, NSUnderlyingErrorKey: failure])
    }

    /// Runs `write`, whose failure is told for the item at `location`.
    static func naming<Outcome>(_ location: URL, _ write: () throws -> Outcome) throws -> Outcome {
        do { return try write() } catch { throw naming(location, error) }
    }

    private static func code(of failure: NSError) -> CocoaError.Code? {
        if failure.domain == NSCocoaErrorDomain {
            let code = CocoaError.Code(rawValue: failure.code)
            return [.fileWriteOutOfSpace, .fileWriteNoPermission, .fileWriteVolumeReadOnly].contains(code) ? code : nil
        }
        guard failure.domain == NSPOSIXErrorDomain else { return nil }
        switch Int32(failure.code) {
        case ENOSPC, EDQUOT: return .fileWriteOutOfSpace
        case EACCES, EPERM: return .fileWriteNoPermission
        case EROFS: return .fileWriteVolumeReadOnly
        default: return nil
        }
    }
}
