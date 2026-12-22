/**
 * File: TabLoadingCover.swift
 * ---------------------------
 * Layer: UI
 * Description: The page-coloured cover with a spinner over a tab whose file takes a while to load, which fades out over it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import SwiftUI

/// Covers a tab loading its first file, once that takes long enough to notice, and fades away over the file when it is
/// there. A file that loads at once shows neither the cover nor a fade.
struct TabLoadingCover: View {
    let isLoading: Bool
    @State private var isShown = false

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
                do { try await Task.sleep(for: .seconds(DelayedAppearance.delaySeconds)) } catch { return }
            }
            isShown = isLoading
        }
    }
}
