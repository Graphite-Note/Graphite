/**
 * File: CanvasCameraDriver.swift
 * ------------------------------
 * Layer: UI
 * Description: Gives the canvas board's camera the display's frames while it moves. It draws nothing, and only it is
 *              updated by the timeline.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

struct CanvasCameraDriver: View {
    let session: CanvasSession

    var body: some View {
        TimelineView(.animation(paused: !session.isCameraMoving && !session.isTrackpadPanReturning)) { timeline in
            Color.clear
                .onChange(of: timeline.date) { _, frame in session.advanceFrame(to: frame) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
