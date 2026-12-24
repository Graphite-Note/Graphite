/**
 * File: CloudFileArrival.swift
 * ----------------------------
 * Layer: Apple
 * Description: Waiting for a file that is only in the cloud to be on this device, without holding a thread the rest of
 *              the app shares.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

/// Waits until a file the provider keeps only in the cloud is on this device. Reading such a file waits for its download
/// inside the read, and a picture's read held one of the two places all pictures are decoded in: two pictures still in
/// iCloud kept every other picture of the app from being shown, those on the device too, until they had arrived, and
/// without a connection until the provider gave up.
public struct CloudFileArrival: Sendable {
    let isOnlyInTheCloud: @Sendable (URL) -> Bool
    /// Downloads the file, returning once it is on the device.
    let download: @Sendable (URL) async throws -> Void

    public static let live = CloudFileArrival(isOnlyInTheCloud: { location in FileProviderConflictVersions.isPlaceholder(location) },
                                              download: { location in try await readFirstByte(of: location) })

    /// Returns at once for a file on the device, which nearly every file is.
    public func wait(for location: URL) async throws {
        guard isOnlyInTheCloud(location) else { return }
        try await download(location)
    }

    /// The reads that wait for downloads, on threads of their own: at most this many, so that a note of many pictures in
    /// the cloud asks for them together.
    private static let downloadQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Graphite.CloudFileArrival"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 8
        return queue
    }()

    /// A coordinated read, which has the provider download the file; its first byte is there once all of it is.
    static func readFirstByte(of location: URL) async throws {
        let intent = NSFileAccessIntent.readingIntent(with: location, options: .withoutChanges)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            NSFileCoordinator(filePresenter: nil).coordinate(with: [intent], queue: downloadQueue) { coordinationError in
                continuation.resume(with: Result {
                    if let coordinationError { throw coordinationError }
                    let handle = try FileHandle(forReadingFrom: intent.url)
                    defer { try? handle.close() } // Nothing was written.
                    _ = try handle.read(upToCount: 1)
                })
            }
        }
    }
}
