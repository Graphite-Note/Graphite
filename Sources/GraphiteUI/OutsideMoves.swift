/**
 * File: OutsideMoves.swift
 * ------------------------
 * Layer: UI
 * Description: Moves by another app or window, followed one after another.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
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

    /// Drops the moves remembered of the vault being left. One being followed ends by itself.
    func forgetVault() {
        unfollowedMoves = UnfollowedMoves()
    }
}
