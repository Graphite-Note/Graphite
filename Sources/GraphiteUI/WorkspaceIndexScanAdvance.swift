/**
 * File: WorkspaceIndexScanAdvance.swift
 * -------------------------------------
 * Layer: UI
 * Description: Waiting for the scan of the vault to read more, for what names a file before the vault has been read.
 *
 * Authors: Bahey Shalash
 * Version: 0.03
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// A scan that was stopped reports nothing more, so a link is also looked for after this long.
    private static let longestWaitBetweenLookups = Duration.seconds(10)

    /// `resolveLink` for a picture shown as soon as it is found: while the vault is still being read, it is looked for again
    /// as the scan goes on.
    func resolveLinkDuringScan(_ target: String, from source: VaultPath, isWiki: Bool = true) async -> VaultPath? {
        var foundPath = await resolveLink(target, from: source, isWiki: isWiki)
        while foundPath == nil, !indexScan.hasFinished, !Task.isCancelled {
            await indexScan.waitForAdvance(atMost: Self.longestWaitBetweenLookups)
            foundPath = await resolveLink(target, from: source, isWiki: isWiki)
        }
        return foundPath
    }
}
