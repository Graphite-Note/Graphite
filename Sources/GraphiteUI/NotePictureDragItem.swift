/**
 * File: NotePictureDragItem.swift
 * -------------------------------
 * Layer: UI
 * Description: What a picture lifted in Live Preview on the iPhone and the iPad carries beside its move
 *              (`TouchEmbedMoving`): how the note links to it, so that a property it is let go on can link to it too.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import UniformTypeIdentifiers

struct NotePictureDragItem: Codable, Equatable {
    let target: String
    let isWiki: Bool

    /// Offered to Graphite alone; other apps are given nothing of a picture moved within its note.
    func register(on provider: NSItemProvider) {
        guard let encoded = try? JSONEncoder().encode(self) else { return } // A string and a flag always encode.
        provider.registerDataRepresentation(forTypeIdentifier: UTType.graphiteNotePicture.identifier, visibility: .ownProcess) { completion in
            completion(encoded, nil)
            return nil
        }
    }

    /// On the main actor, as the drop's other readers: item providers are not `Sendable`.
    @MainActor
    static func load(from provider: NSItemProvider) async -> NotePictureDragItem? {
        guard provider.hasItemConformingToTypeIdentifier(UTType.graphiteNotePicture.identifier) else { return nil }
        return await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.graphiteNotePicture.identifier) { encoded, _ in
                let item = encoded.flatMap { encoded in try? JSONDecoder().decode(NotePictureDragItem.self, from: encoded) } // Unreadable: no picture.
                continuation.resume(returning: item)
            }
        }
    }
}

extension UTType {
    /// Declared in the app's Info.plist; used only for drags inside Graphite.
    static let graphiteNotePicture = UTType(exportedAs: "com.graphite.study.note-picture", conformingTo: .data)
}
