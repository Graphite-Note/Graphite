/**
 * File: OutsideMoves.swift
 * ------------------------
 * Layer: UI
 * Description: Moves by another app or window, followed one after another, and what another window deleted meanwhile.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

/// The order in which a window follows the moves it did not make, and those that led nowhere so far. How the open documents
/// follow one is `WorkspaceMovesAndDrops.swift`'s.
@MainActor
final class OutsideMoves {
    /// The last move being followed, which the next one waits for.
    private var latest: Task<Void, Never>?
    private var unfollowedMoves = UnfollowedMoves()
    /// What other windows deleted within the last moments: macOS can report the move that brought an item there later.
    private var deletions: [(path: VaultPath, time: Duration)] = []
    private let clock: any ApplicationClock

    init(clock: any ApplicationClock) {
        self.clock = clock
    }

    /// Runs `follow` once every move reported before has been followed, and returns when it has ended.
    func inTurn(_ follow: @escaping @MainActor () async -> Void) async {
        let earlierMove = latest
        let following = Task {
            await earlierMove?.value
            await follow()
        }
        latest = following
        await following.value
    }

    /// What to follow for a move just reported (`UnfollowedMoves.ways(goingOnWith:at:)`).
    func ways(goingOnWith move: UnfollowedMoves.Move) -> [UnfollowedMoves.Move] {
        unfollowedMoves.ways(goingOnWith: move, at: clock.now)
    }

    /// The item had left `move`'s new place again when the window looked.
    func remember(_ move: UnfollowedMoves.Move) {
        unfollowedMoves.remember(move, at: clock.now)
    }

    /// Another window deleted the item at `path`.
    /// - Returns: Where the items it held had been before moves that led nowhere here, which are items deleted as well.
    func rememberDeletion(of path: VaultPath) -> [VaultPath] {
        deletions.append((path, clock.now))
        return unfollowedMoves.takeOldPlaces(ofItemsMovedInside: path, at: clock.now)
    }

    /// The items other windows deleted lately that were at `path`, in it, or a folder around it.
    func deletionsLately(touching path: VaultPath) -> [VaultPath] {
        deletions.removeAll { deletion in clock.now - deletion.time > UnfollowedMoves.memory }
        return deletions.map(\.path).filter { deletedPath in deletedPath.isInside(path) || path.isInside(deletedPath) }
    }

    /// Drops the moves and deletions remembered of the vault being left. A move being followed ends by itself.
    func forgetVault() {
        unfollowedMoves = UnfollowedMoves()
        deletions = []
    }
}
