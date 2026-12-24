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

/// Appears only when opening takes long enough to notice, avoiding a flash.
struct DelayedProgressView: View {
    @State private var isVisible = false
    var body: some View {
        ProgressView().controlSize(.large)
            .opacity(isVisible ? 1 : 0)
            .task {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return } // the view went away first
                isVisible = true
            }
    }
}
