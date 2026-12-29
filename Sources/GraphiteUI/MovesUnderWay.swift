/**
 * File: MovesUnderWay.swift
 * -------------------------
 * Layer: UI
 * Description: Which items a window is moving now, and the message that says so once a move takes a moment.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// The items with a move or rename under way.
@MainActor
final class MovesUnderWay {
    /// How long a move runs before it says so. A big folder's links are planned and rewritten
    /// before the file tree changes, which otherwise looks as if nothing is happening.
    private static let progressDelay = Duration.seconds(1)

    /// A second request for one of these is ignored (the title bar can report the same rename twice).
    private(set) var paths: Set<VaultPath> = []
    private let clock: any ApplicationClock
    private let showMessage: @MainActor (String) -> Void
    /// Takes the message away, unless another shows by then.
    private let removeMessage: @MainActor (String) -> Void

    init(clock: any ApplicationClock, showMessage: @escaping @MainActor (String) -> Void, removeMessage: @escaping @MainActor (String) -> Void) {
        self.clock = clock
        self.showMessage = showMessage
        self.removeMessage = removeMessage
    }

    /// Runs `move`, with `path` shown as being moved until it returns.
    func including<Outcome>(_ path: VaultPath, _ move: @MainActor () async -> Outcome) async -> Outcome {
        paths.insert(path)
        let stopShowingProgress = startShowingProgress(of: path)
        defer {
            paths.remove(path)
            stopShowingProgress()
        }
        return await move()
    }

    /// Says that `path` is being moved, once that has taken a moment.
    /// - Returns: What to call as the move ends; another message by then stays.
    func startShowingProgress(of path: VaultPath) -> () -> Void {
        let message = "Moving “\(path.name)”…"
        let showing = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.progressDelay) } catch { return }
            self?.showMessage(message)
        }
        return { [weak self] in
            showing.cancel()
            self?.removeMessage(message)
        }
    }
}
