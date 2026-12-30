/**
 * File: SavedPDFVersions.swift
 * ----------------------------
 * Layer: UI
 * Description: Which version of a PDF each save in a window's tab made from which, for the life of the process.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

/// The saves of PDFs in every window's tabs, by the digests of the versions. A window with edits of its own takes another
/// window's save only when it was made from the version it shows: an older one that a sync puts back lacks what was saved
/// since, and is asked about.
struct SavedPDFVersions {
    private var replacedVersions: [String: String] = [:]
    private var versionsSavedOver: Set<String> = []

    @MainActor
    mutating func recordSave(in session: PDFSession) {
        guard let replacedVersion = session.versionReplacedByLastSave, replacedVersion != session.shownVersion else { return }
        replacedVersions[session.shownVersion.digest] = replacedVersion.digest
        versionsSavedOver.insert(replacedVersion.digest)
        versionsSavedOver.remove(session.shownVersion.digest)
    }

    /// Whether `version` was made from `shownVersion`, by one save or several, and none was made from it.
    func isLatest(_ version: FileRevision, madeFrom shownVersion: FileRevision) -> Bool {
        guard !versionsSavedOver.contains(version.digest) else { return false }
        var earlierVersion = version.digest, versionsFollowed: Set<String> = []
        while let replacedVersion = replacedVersions[earlierVersion], versionsFollowed.insert(earlierVersion).inserted {
            if replacedVersion == shownVersion.digest { return true }
            earlierVersion = replacedVersion
        }
        return false
    }
}
