/**
 * File: TabLoadingCover.swift
 * ---------------------------
 * Layer: UI
 * Description: The page-coloured cover with a spinner over a tab whose file takes a while to load, which fades out over it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import SwiftUI

/// Covers a tab loading its first file, once that takes long enough to notice, and fades away over the file when it is
/// there. A file that loads at once shows neither the cover nor a fade.
struct TabLoadingCover: View {
    let isLoading: Bool
    /// For the file a vault opens on: the wait that began before the tab was there. Its wheel goes on under the cover.
    private let earlierWait: DocumentsOnTheirWay?
    @State private var isShown: Bool

    init(isLoading: Bool, earlierWait: DocumentsOnTheirWay? = nil) {
        self.isLoading = isLoading
        self.earlierWait = earlierWait
        _isShown = State(initialValue: isLoading && earlierWait.map { wait in wait.remainingDelay == .zero } ?? false)
    }

    var body: some View {
        ZStack {
            if isShown {
                ZStack {
                    GraphiteChrome.barBackground
                    ProgressView().controlSize(.large)
                }
                // Opacity alone, so Reduce Motion keeps it.
                .transition(.opacity)
            }
        }
        .animation(isShown ? nil : GraphiteMotion.spring(for: .surface), value: isShown)
        .allowsHitTesting(false)
        .task(id: isLoading) {
            if isLoading {
                // Cancelled: the file is there, or the tab went away.
                let delay = earlierWait?.remainingDelay ?? .seconds(DelayedAppearance.delaySeconds)
                do { try await Task.sleep(for: delay) } catch { return }
            }
            isShown = isLoading
        }
    }
}
