/**
 * File: WorkspaceScanFollowUp.swift
 * ---------------------------------
 * Layer: UI
 * Description: What a window does once a scan finds changes: another app reported something without naming what changed in it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

/// Another app reported the vault's folder, or a folder in it. A sync does so again and again with nothing changed inside, and
/// rebuilding the open documents draws every picture in them again, so both wait for the scan that follows the report.
struct WorkspaceScanFollowUp {
    /// The root is listed again, and the open documents rebuilt.
    var isRefreshWaiting = false
    /// The open documents are rebuilt.
    private(set) var isRedrawWaiting = false
    /// A scan found changes that no report had told of yet. The scan for that report finds nothing more.
    private(set) var hasChangesNotDrawn = false

    /// Leaves the rebuild to the scan that is to follow.
    /// - Returns: Whether it can wait. Not for changes a scan found before the report came.
    mutating func waitToRedraw() -> Bool {
        guard !hasChangesNotDrawn else {
            hasChangesNotDrawn = false
            return false
        }
        isRedrawWaiting = true
        return true
    }

    /// What is due now that a scan found changes. With another scan queued, the changes may not be those reported: what
    /// waits is done now and once more after a later scan that finds some.
    mutating func scanFoundChanges(isAnotherScanQueued: Bool) -> (listsRoot: Bool, redraws: Bool) {
        let due = (listsRoot: isRefreshWaiting, redraws: isRefreshWaiting || isRedrawWaiting)
        hasChangesNotDrawn = !due.redraws
        if !isAnotherScanQueued {
            isRefreshWaiting = false
            isRedrawWaiting = false
        }
        return due
    }
}
