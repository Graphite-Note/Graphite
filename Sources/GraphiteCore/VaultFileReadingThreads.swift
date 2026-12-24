/**
 * File: VaultFileReadingThreads.swift
 * -----------------------------------
 * Layer: Core
 * Description: The threads on which the vault's files are read, so that files iCloud has not delivered never use up those
 *              the files on the device are read on.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

/// Runs the reading of a file on a thread that may wait for it. A file only in the cloud holds its thread until it is
/// downloaded, which can take hours, and the system gives a process a limited number of threads: with 90 of them waiting
/// (measured on a Mac), no other reading began. So at most `cloudFilesReadAtOnce` such files are read at a time.
struct VaultFileReadingThreads: Sendable {
    /// Well below the number of threads the system gives a process.
    static let cloudFilesReadAtOnce = 32

    /// One for the whole app, as the threads are.
    private static let cloudFileQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Graphite.VaultFilesInTheCloud"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = cloudFilesReadAtOnce
        return queue
    }()

    static let live = VaultFileReadingThreads(isOnlyInTheCloud: { location in
        var fileStatus = stat()
        // Asking for the flag downloads nothing.
        return lstat(location.path, &fileStatus) == 0 && fileStatus.st_flags & UInt32(SF_DATALESS) != 0
    })

    let isOnlyInTheCloud: @Sendable (URL) -> Bool

    func read<Contents: Sendable>(_ location: URL, _ reading: @escaping @Sendable (URL) throws -> Contents) async throws -> Contents {
        let isAwaited = isOnlyInTheCloud(location)
        return try await withCheckedThrowingContinuation { continuation in
            let readFile: @Sendable () -> Void = { continuation.resume(with: Result { try reading(location) }) }
            if isAwaited { Self.cloudFileQueue.addOperation(readFile) } else { DispatchQueue.global(qos: .userInitiated).async(execute: readFile) }
        }
    }
}
