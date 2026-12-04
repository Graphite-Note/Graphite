/**
 * File: IndexArrivalTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: A vault opened again, as on a cold launch, shows its documents before its index is there. What they
 *              looked up meanwhile found nothing, and the index's arrival makes them look again, also when its scan
 *              finds the vault unchanged (Docs/iPad-UX-todo.md, the cold-launch embeds).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

/// Seen 2026-12-04 on the iPad: opening "Drawings in notes" by a link on a cold launch showed "Circuit drawing.png is not
/// in this vault yet" for pictures that were in the vault, until something else in the vault changed. An embed not found
/// looks again when `indexVersion` moves, and neither the index's arrival nor a scan finding the vault as the index kept
/// it moved it.
@MainActor
final class IndexArrivalTests: XCTestCase {
    func testAnEmbedLookedUpBeforeTheIndexArrivedIsLookedUpAgainWhenItArrives() async throws {
        let vault = try TemporaryVault.make(prefix: "IndexArrival", files: [
            "Drawings in notes.md": "# Drawings in notes\n\n![[Circuit drawing.png]]\n",
            "Attachments/Circuit drawing.png": "picture",
        ], for: self).root
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let note = try VaultPath("Drawings in notes.md")
        let picture = try VaultPath("Attachments/Circuit drawing.png")

        // The launch before: the vault is indexed and the index kept in the device's caches.
        var earlierLaunch: WorkspaceModel? = device.makeWorkspace()
        try await earlierLaunch?.openFolderAsVault(vault)
        try await waitUntil("the earlier launch's scan ends") { earlierLaunch?.hasCompletedIndexScan == true }
        let foundEarlier = await earlierLaunch?.resolveLink("Circuit drawing.png", from: note)
        XCTAssertEqual(foundEarlier, picture)
        earlierLaunch = nil

        // The cold launch: the documents can show while the index is still being opened.
        let workspace = device.makeWorkspace()
        let opening = Task { try await workspace.openFolderAsVault(vault) }
        try await waitUntil("the vault's documents can show", pollingIntervalSeconds: 0.001) { workspace.store != nil }
        XCTAssertNil(workspace.index, "The documents show before the index is there.")
        let foundBeforeTheIndex = await workspace.resolveLink("Circuit drawing.png", from: note)
        XCTAssertNil(foundBeforeTheIndex, "Without the index, a picture in another folder is not found.")
        let versionBeforeTheIndex = workspace.indexVersion

        try await opening.value
        try await waitUntil("the cold launch's scan ends") { workspace.hasCompletedIndexScan }
        XCTAssertNotEqual(workspace.indexVersion, versionBeforeTheIndex,
                          "The index's arrival tells the embeds that found nothing to look again, though the scan found no change.")
        let foundWithTheIndex = await workspace.resolveLink("Circuit drawing.png", from: note)
        XCTAssertEqual(foundWithTheIndex, picture)
    }
}
