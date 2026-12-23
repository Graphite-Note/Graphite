/**
 * File: WorkspaceIndexScanAdvance.swift
 * -------------------------------------
 * Layer: UI
 * Description: Waiting for the scan of the vault to read more, for what names a file before the vault has been read.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 22/12/2026
 */

import Foundation

extension WorkspaceModel {
    /// Waits until the vault's scan reports that it read more files or ended, or until `limit` has passed.
    func indexScanAdvance(atMost limit: Duration) async {
        guard !hasCompletedIndexScan else { return }
        let (advances, advanced) = AsyncStream.makeStream(of: Void.self)
        withObservationTracking {
            _ = hasCompletedIndexScan
            _ = indexingProgress
        } onChange: {
            advanced.finish()
        }
        let timeLimit = Task { [clock] in
            try? await clock.sleep(for: limit) // Cancelled: the scan advanced first.
            advanced.finish()
        }
        for await _ in advances {}
        timeLimit.cancel()
    }
}
