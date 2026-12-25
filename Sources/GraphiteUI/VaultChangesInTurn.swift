/**
 * File: VaultChangesInTurn.swift
 * ------------------------------
 * Layer: UI
 * Description: The moves and renames in one vault, one after another in whichever window they were asked for, and the paths
 *              of those that wait, which follow the ones before them.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

/// A move or rename asked for and not made yet: its turn has not come, or the person is asked about links first.
@MainActor
final class RequestedMove {
    /// The paths as they were asked for, by which whoever asked knows the move.
    nonisolated let askedPath: VaultPath
    nonisolated let askedDestination: VaultPath
    /// Where the item is now, and where it goes: a folder around either may have been renamed meanwhile.
    private(set) var path: VaultPath
    private(set) var destination: VaultPath
    /// What must be in its file before the move: the item, and an open note of its new name whose file is gone, which would
    /// become one with it.
    var itemsToSaveFirst: [VaultPath] { [path, destination] }
    /// Whether anything in the vault moved since the move was asked for or last planned: the links read for it are then out of date.
    private(set) var isOvertaken = false
    /// Whether the item was deleted meanwhile: what has its path by now is another item.
    private(set) var isItemDeleted = false
    /// When this takes an earlier move back, the notes that one rewrote, as they were before it; else nil.
    let textsBeforeMove: [VaultPath: NoteTextBeforeMove]?

    init(_ path: VaultPath, to destination: VaultPath, givingBack textsBeforeMove: [VaultPath: NoteTextBeforeMove]? = nil) {
        askedPath = path
        askedDestination = destination
        self.path = path
        self.destination = destination
        self.textsBeforeMove = textsBeforeMove
    }

    /// Another item moved first.
    fileprivate func followMove(from oldPath: VaultPath, to newPath: VaultPath) {
        isOvertaken = true
        // A path that cannot be named there stays as it is, and the move says that the item is gone.
        if path.isInside(oldPath), let movedPath = try? path.replacingPrefix(oldPath, with: newPath) { path = movedPath } // see above
        if destination.parent.isInside(oldPath), !oldPath.rawValue.isEmpty,
           let movedDestination = try? destination.replacingPrefix(oldPath, with: newPath) { destination = movedDestination } // see above
    }

    /// The links are read for it from here on, in its turn.
    fileprivate func planningBegins() { isOvertaken = false }

    /// The links are read for another move, which takes in what was written since this one's were.
    fileprivate func linksWereReadForAnother() { isOvertaken = true }

    fileprivate func itemDeleted(_ deletedPath: VaultPath) {
        if path.isInside(deletedPath) { isItemDeleted = true }
    }
}

/// Of two moves at once, the second had read the notes linking to both items before the first wrote them, and left its links
/// in them as they were. Every window on the vault shares one of these (`ProcessServices.vaultChangesInTurn(forVault:)`).
@MainActor
final class VaultChangesInTurn {
    /// The change that has the turn, and those that wait for it, in the order they were asked for.
    private var turnUnderWay: UUID?
    private var waitingTurns: [(turn: UUID, begins: CheckedContinuation<Void, Never>)] = []
    /// How long the others wait for an item whose file provider does not answer the move. No note is written before that.
    private static let longestWaitForFileProvider = Duration.seconds(10)
    /// Those still held by whoever asked for them; a question closed without an answer lets go of its own.
    private let requestedMoves = NSHashTable<RequestedMove>.weakObjects()
    /// The index learning where the last moves put things, which the next move waits for.
    var indexRefreshFollowingMoves: Task<Void, Never>?

    /// The notes and canvases Graphite has written since they were last read for a move: a plan made before holds their text of
    /// before. No plan rewrites another kind of file.
    private(set) var filesWrittenSincePlan: Set<VaultPath> = []

    func filesWereWritten(_ paths: [VaultPath]) {
        filesWrittenSincePlan.formUnion(paths.lazy.filter { path in [.markdown, .canvas].contains(DocumentKind(path: path)) })
    }

    /// The links are read for `request` from here on.
    /// - Returns: What the index must read again first.
    func planningBegins(for request: RequestedMove) -> [VaultPath] {
        defer { filesWrittenSincePlan = [] }
        // Another window's question about links may be open, with those files as they were before.
        if !filesWrittenSincePlan.isEmpty { requestedMoves.allObjects.forEach { requestedMove in requestedMove.linksWereReadForAnother() } }
        request.planningBegins()
        return Array(filesWrittenSincePlan)
    }

    /// A move that may have to wait: its paths follow every move made before its own.
    func request(_ path: VaultPath, to destination: VaultPath, givingBack textsBeforeMove: [VaultPath: NoteTextBeforeMove]? = nil) -> RequestedMove {
        let requestedMove = RequestedMove(path, to: destination, givingBack: textsBeforeMove)
        requestedMoves.add(requestedMove)
        return requestedMove
    }

    /// Runs `change` once every change that was begun or was waiting before it has ended.
    func inTurn<Outcome>(_ change: @MainActor () async throws -> Outcome) async rethrows -> Outcome {
        let turn = UUID()
        if turnUnderWay == nil {
            turnUnderWay = turn
        } else {
            await withCheckedContinuation { begins in waitingTurns.append((turn, begins)) }
        }
        defer { end(turn) }
        return try await change()
    }

    /// The next one's turn, unless `turn` was given up before.
    private func end(_ turn: UUID) {
        guard turnUnderWay == turn else { return }
        guard !waitingTurns.isEmpty else { return turnUnderWay = nil }
        let next = waitingTurns.removeFirst()
        turnUnderWay = next.turn
        next.begins.resume()
    }

    /// Moves an item, in the turn that has begun. While its file provider does not answer, which can be for ever, the others stop
    /// waiting after a time: a rename in any window of the vault would otherwise not be made until Graphite quits.
    /// - Parameters:
    ///   - whenUnanswered: Lets go of what else is held for the move.
    ///   - move: Calls its argument once the item has moved: what is left then, writing the links, comes to an end.
    func moveItem<Outcome>(clock: any ApplicationClock, whenUnanswered: @escaping @MainActor () -> Void = {},
                           _ move: @MainActor (_ itemDidMove: @escaping @Sendable () -> Void) async throws -> Outcome) async rethrows -> Outcome {
        let turn = turnUnderWay
        let timeLimit = Task { [weak self] in
            do { try await clock.sleep(for: Self.longestWaitForFileProvider) } catch { return } // It has moved, or was refused.
            guard !Task.isCancelled else { return }
            whenUnanswered()
            if let turn { self?.end(turn) }
        }
        defer { timeLimit.cancel() }
        return try await move { timeLimit.cancel() }
    }

    /// The item is at its new place, for the moves that wait.
    func itemMoved(from oldPath: VaultPath, to newPath: VaultPath) {
        for requestedMove in requestedMoves.allObjects { requestedMove.followMove(from: oldPath, to: newPath) }
    }

    /// The item is no longer in the vault, for the moves that wait.
    func itemDeleted(_ path: VaultPath) {
        for requestedMove in requestedMoves.allObjects { requestedMove.itemDeleted(path) }
    }
}
