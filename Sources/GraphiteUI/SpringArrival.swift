/**
 * File: SpringArrival.swift
 * -------------------------
 * Layer: UI
 * Description: Ends the wait for a spring once it is where it is going: it is there after its settle time and reports its
 *              end only later, while what waits for that end would still hold back every touch.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

@MainActor
enum SpringArrival {
    /// `finish`, once: for a wait that both the spring's end and its settle time finish.
    static func once(_ finish: @escaping () -> Void) -> () -> Void {
        var hasFinished = false
        return {
            guard !hasFinished else { return }
            hasFinished = true
            finish()
        }
    }

    /// Runs `arrive` once the spring of `role` has had its settle time.
    static func whenSettled(_ role: MotionRole, clock: any ApplicationClock = LiveApplicationClock(), _ arrive: @escaping () -> Void) {
        Task { @MainActor in
            try? await clock.sleep(for: .seconds(GraphiteMotion.settleSeconds(for: role))) // A cancelled wait only finishes sooner, which `once` allows.
            arrive()
        }
    }
}
