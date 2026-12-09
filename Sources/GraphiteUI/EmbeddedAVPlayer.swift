/**
 * File: EmbeddedAVPlayer.swift
 * ----------------------------
 * Layer: UI
 * Description: The player of an embedded video or recording. One plays at a time: starting one, from its embed, its
 *              system controls or the picture viewer, pauses the others.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import AVFoundation
import Foundation

/// The player of an embedded video or recording (`EmbeddedMediaPlayback`), of its own class so that each knows when
/// another embedded one starts. AVFoundation tells of every change of a player's rate (`AVPlayer.rateDidChangeNotification`),
/// whichever control made it, the embed's Play, the system player's own controls or the picture viewer, so the one that
/// starts pauses the others, as Photos and Safari do. A player that is not embedded (a recording being made, Read Aloud)
/// neither pauses one nor is paused.
final class EmbeddedAVPlayer: AVPlayer {
    /// Pauses this player whenever another embedded player starts, until the returned observer is removed.
    nonisolated func pauseWhenAnotherStarts() -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: AVPlayer.rateDidChangeNotification, object: nil, queue: .main) { [weak self] notification in
            guard let self, let startedPlayer = notification.object as? EmbeddedAVPlayer, startedPlayer !== self,
                  startedPlayer.rate != 0, rate != 0 else { return }
            pause()
        }
    }
}
