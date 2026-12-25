/**
 * File: NoteTextBeforeMove.swift
 * ------------------------------
 * Layer: Core
 * Description: What a move changed in the notes and canvases linking to the item, kept so that taking the move back writes
 *              their links again as they were written.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Foundation

/// The part of a note or canvas a move rewrote, from its first changed byte to its last, as it was before.
public struct NoteTextBeforeMove: Sendable, Equatable {
    /// The file as the move left it. One changed since has links nobody knows the earlier text of.
    private let revisionAfterMove: FileRevision
    private let unchangedStartLength: Int
    private let unchangedEndLength: Int
    private let changedPart: Data

    public init(before: Data, after: Data) {
        let shorterLength = min(before.count, after.count)
        var startLength = 0, endLength = 0
        before.withUnsafeBytes { earlier in
            after.withUnsafeBytes { later in
                while startLength < shorterLength, earlier[startLength] == later[startLength] { startLength += 1 }
                while endLength < shorterLength - startLength, earlier[earlier.count - 1 - endLength] == later[later.count - 1 - endLength] {
                    endLength += 1
                }
            }
        }
        revisionAfterMove = .of(after)
        unchangedStartLength = startLength
        unchangedEndLength = endLength
        changedPart = Data(before.dropFirst(startLength).dropLast(endLength))
    }

    /// The bytes kept.
    public var size: Int { changedPart.count }

    /// The file as it was before the move, from its bytes now; nil when it was changed since.
    public func data(from snapshot: FileSnapshot) -> Data? {
        guard snapshot.revision == revisionAfterMove, snapshot.data.count >= unchangedStartLength + unchangedEndLength else { return nil }
        return Data(snapshot.data.prefix(unchangedStartLength)) + changedPart + Data(snapshot.data.suffix(unchangedEndLength))
    }
}
