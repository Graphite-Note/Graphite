/**
 * File: PlayerStopObservation.swift
 * ---------------------------------
 * Layer: UI
 * Description: Tells when a player stops: at the end of its recording, when a call or another app interrupts it,
 *              or when it is paused.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import AVFoundation

/// Calls a handler on the main actor each time a player's status becomes paused, until it is stopped.
///
/// Key-value observing calls its closure for every change of the status. The async sequence of
/// `publisher(for: \.timeControlStatus).values` asks for one value at a time and loses the changes made while it
/// is not waiting for one, so a recording shorter than a second could play and end without it seeing either.
@MainActor
final class PlayerStopObservation {
    private var observation: NSKeyValueObservation?

    /// Observes `player`, first ending the observation of the player observed before.
    func start(on player: AVPlayer, handler: @escaping @MainActor @Sendable () -> Void) {
        stop()
        observation = player.observe(\.timeControlStatus, options: [.new]) { observedPlayer, _ in
            guard observedPlayer.timeControlStatus == .paused else { return }
            Task { @MainActor in handler() }
        }
    }

    /// Ends the observation. Does nothing when there is none.
    func stop() {
        observation?.invalidate()
        observation = nil
    }
}
