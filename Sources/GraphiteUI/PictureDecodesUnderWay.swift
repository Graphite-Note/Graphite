/**
 * File: PictureDecodesUnderWay.swift
 * ----------------------------------
 * Layer: UI
 * Description: One decode for everyone who asks for the same picture at the same size while it is being decoded.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import Synchronization

/// The pictures being decoded now. A picture decoded ahead of a scroll is asked for again by its view as it comes on
/// screen: the view waits for the decode under way, where it once started a second one of the same dozen megapixels.
final class PictureDecodesUnderWay: Sendable {
    private struct Decode {
        let identifier: Int
        let task: Task<ReadingThumbnail, any Error>
        var waiterCount: Int
    }

    private struct State {
        var decodesByKey: [String: Decode] = [:]
        var nextIdentifier = 0
    }

    private let state = Mutex(State())

    /// The picture `decode` makes, or the one a decode under way for `key` makes. The decode is given up once nobody
    /// waits for it any more.
    func thumbnail(for key: String, decode: @escaping @Sendable () async throws -> ReadingThumbnail) async throws -> ReadingThumbnail {
        let (identifier, task) = state.withLock { state in
            if var underWay = state.decodesByKey[key] {
                underWay.waiterCount += 1
                state.decodesByKey[key] = underWay
                return (underWay.identifier, underWay.task)
            }
            let identifier = state.nextIdentifier
            state.nextIdentifier += 1
            let task = Task {
                defer { self.forget(key, identifier) }
                return try await decode()
            }
            state.decodesByKey[key] = Decode(identifier: identifier, task: task, waiterCount: 1)
            return (identifier, task)
        }
        return try await withTaskCancellationHandler {
            let thumbnail = try await task.value
            try Task.checkCancellation()
            return thumbnail
        } onCancel: {
            stopWaiting(for: key, identifier)
        }
    }

    /// How many wait for the decode under way for `key`: 0 while there is none.
    func waiterCount(for key: String) -> Int { state.withLock { state in state.decodesByKey[key]?.waiterCount ?? 0 } }

    private func forget(_ key: String, _ identifier: Int) {
        state.withLock { state in
            if state.decodesByKey[key]?.identifier == identifier { state.decodesByKey[key] = nil }
        }
    }

    private func stopWaiting(for key: String, _ identifier: Int) {
        let abandonedTask = state.withLock { state -> Task<ReadingThumbnail, any Error>? in
            guard var underWay = state.decodesByKey[key], underWay.identifier == identifier else { return nil }
            underWay.waiterCount -= 1
            // Forgotten at once: whoever asks next starts a decode that is not being given up.
            state.decodesByKey[key] = underWay.waiterCount > 0 ? underWay : nil
            return underWay.waiterCount > 0 ? nil : underWay.task
        }
        abandonedTask?.cancel()
    }
}
