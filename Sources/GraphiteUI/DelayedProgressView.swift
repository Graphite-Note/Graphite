/**
 * File: DelayedProgressView.swift
 * -------------------------------
 * Layer: UI
 * Description: A spinner for opening a file, shown only once opening takes long enough to notice.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI

/// Fades in only when opening takes long enough to notice, avoiding a flash.
struct DelayedProgressView: View {
    /// The wait this view begins and shares with what stands in after it, as at a launch; nil for one of its own.
    var sharedWait: DocumentsOnTheirWay? = nil
    @State private var isVisible = false
    var body: some View {
        ProgressView().controlSize(.large)
            .opacity(isVisible ? 1 : 0)
            .task {
                sharedWait?.beginWait()
                let delay = sharedWait?.remainingDelay ?? .seconds(DelayedAppearance.delaySeconds)
                do { try await Task.sleep(for: delay) } catch { return } // the view went away first
                // Opacity alone, so Reduce Motion keeps it. A wheel that goes on for the one before it does not fade in again.
                withAnimation(delay > .zero ? GraphiteMotion.spring(for: .control) : nil) { isVisible = true }
            }
    }
}
