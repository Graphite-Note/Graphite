/**
 * File: RecordingRecoveryOffers.swift
 * -----------------------------------
 * Layer: UI
 * Description: The unfinished recording a window offers back, one at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import Observation
import GraphiteCore

@MainActor @Observable
final class RecordingRecoveryOffers {
    /// An unfinished recording offered back.
    var current: RecoverableRecording?
    /// Unfinished recordings whose saving just failed: not offered again until the next launch, so the alert does not
    /// come straight back with the error. The recording stays on disk for then.
    @ObservationIgnored private var notOfferedAgain: Set<URL> = []

    /// Offers the first of `unfinished` that has not failed since the launch, or nothing.
    func offerFirst(of unfinished: [RecoverableRecording]) {
        current = unfinished.first { recording in !notOfferedAgain.contains(recording.id) }
    }

    func doNotOfferAgain(_ recording: RecoverableRecording) {
        notOfferedAgain.insert(recording.id)
    }
}
