/**
 * File: WorkspaceOpeningFromFileList.swift
 * ----------------------------------------
 * Layer: UI
 * Description: Opening a file from the file list: its row is marked in the tap itself, and the file is loaded once the
 *              mark has been drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore
#if canImport(UIKit)
import UIKit
#endif

extension WorkspaceModel {
    /// Marks the row of a file tapped in the file list and opens the file once the mark is on screen. Building a note
    /// keeps the main thread busy, so a mark set in the same frame was not drawn before the note slid in, and the row
    /// stood unmarked after the tap's own highlight had gone.
    /// - Parameter markIsDrawn: Returns once the mark set before it was called is on screen.
    @discardableResult
    func openFromFileList(_ path: VaultPath,
                          afterMarkIsDrawn markIsDrawn: @escaping @MainActor () async -> Void = { await DrawnFrame.next() }) -> Task<Void, Never> {
        fileBeingOpened = path
        return Task {
            await markIsDrawn()
            // Another row was tapped meanwhile: that file opens instead.
            guard fileBeingOpened == path else { return }
            await open(path)
            // `open` clears the mark of the path as the vault stores it, which may be written differently.
            if fileBeingOpened == path { fileBeingOpened = nil }
        }
    }
}

/// Waits for what was just changed to be on screen.
@MainActor
enum DrawnFrame {
    #if canImport(UIKit)
    /// Returns at the second refresh of the display from now: the change is committed after the first.
    static func next() async {
        await withCheckedContinuation { continuation in
            RefreshCounter(refreshCount: 2) { continuation.resume() }.start()
        }
    }

    /// Counts refreshes of the display and ends itself. The display link holds it until then.
    private final class RefreshCounter: NSObject {
        private var remainingRefreshCount: Int
        private let finished: () -> Void

        init(refreshCount: Int, finished: @escaping () -> Void) {
            remainingRefreshCount = refreshCount
            self.finished = finished
        }

        func start() {
            CADisplayLink(target: self, selector: #selector(displayRefreshed(_:))).add(to: .main, forMode: .common)
        }

        @objc private func displayRefreshed(_ link: CADisplayLink) {
            remainingRefreshCount -= 1
            guard remainingRefreshCount == 0 else { return }
            link.invalidate()
            finished()
        }
    }
    #else
    /// The Mac's file tree marks its own selection.
    static func next() async {}
    #endif
}
