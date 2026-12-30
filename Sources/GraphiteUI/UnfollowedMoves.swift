/**
 * File: UnfollowedMoves.swift
 * ---------------------------
 * Layer: UI
 * Description: Moves by another app that led to a place the item had left again when the window looked: the next move from
 *              there leads the open documents on from where they are.
 *
 * Authors: Bahey Shalash
 * Version: 0.21
 * Date: 30/12/2026
 */

import GraphiteCore

struct UnfollowedMoves {
    struct Move: Equatable {
        let oldPath: VaultPath
        let newPath: VaultPath
    }

    /// The moves of one item come within moments. A later one from the same place is another item's.
    static let memory: Duration = .seconds(10)

    private var moves: [(move: Move, time: Duration)] = []

    mutating func remember(_ move: Move, at time: Duration) { moves.append((move, time)) }

    /// Where the items came from that a move brought inside `path`, which are no longer remembered: they went with it.
    mutating func takeOldPlaces(ofItemsMovedInside path: VaultPath, at time: Duration) -> [VaultPath] {
        moves.removeAll { remembered in time - remembered.time > Self.memory }
        let oldPlaces = moves.filter { remembered in remembered.move.newPath.isInside(path) }.map(\.move.oldPath)
        moves.removeAll { remembered in remembered.move.newPath.isInside(path) }
        return oldPlaces
    }

    /// What to follow for a move just reported: the ways of items that passed through its old place, the latest first (an item
    /// moved out of a folder is not where the folder went), and then the move itself. The ways that go on with it are no
    /// longer remembered.
    mutating func ways(goingOnWith move: Move, at time: Duration) -> [Move] {
        moves.removeAll { remembered in time - remembered.time > Self.memory }
        var ways: [Move] = []
        for index in moves.indices.reversed() {
            let earlier = moves[index].move
            if earlier.newPath.isInside(move.oldPath) {
                if let newPath = try? earlier.newPath.replacingPrefix(move.oldPath, with: move.newPath) { // No such place: it ends there.
                    ways.append(Move(oldPath: earlier.oldPath, newPath: newPath))
                }
                moves.remove(at: index)
            } else if move.oldPath.isInside(earlier.newPath), let oldPath = try? move.oldPath.replacingPrefix(earlier.newPath, with: earlier.oldPath) { // As above.
                ways.append(Move(oldPath: oldPath, newPath: move.newPath))
            }
        }
        // Another item stands now where these led: theirs was thrown away there, or it would have been reported to go on.
        moves.removeAll { remembered in remembered.move.newPath.isInside(move.newPath) }
        return ways.filter { way in way.oldPath != way.newPath } + [move]
    }
}
