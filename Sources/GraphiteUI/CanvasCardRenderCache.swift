/**
 * File: CanvasCardRenderCache.swift
 * ---------------------------------
 * Layer: UI
 * Description: The builds of the Markdown on a canvas's cards, kept while the canvas is open.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

/// Reading-view builds of card text, kept while the canvas is open so a card that
/// scrolls back into view, or is shown again after a zoom, does not build again.
@MainActor
final class CanvasCardRenderCache {
    struct Build {
        let key: ReadingBuildKey
        let blocks: [RenderedBlock]
        let hasMissingEmbeds: Bool
    }

    private struct Entry: Hashable {
        let sourcePath: VaultPath
        let source: String
    }

    private var builds: [Entry: Build] = [:]
    /// Oldest first, to let go of the builds used longest ago.
    private var entriesByAge: [Entry] = []
    private static let maximumBuildCount = 300

    func build(of source: String, sourcePath: VaultPath, root: URL, configuration: ReadingConfiguration) -> Build? {
        guard let build = builds[Entry(sourcePath: sourcePath, source: source)],
              build.key.describesBuild(of: source, path: sourcePath, root: root, configuration: configuration) else { return nil }
        return build
    }

    /// The build made last for this text, whose embedded files may have changed since: it stays up while they are built again.
    func lastBuild(of source: String, sourcePath: VaultPath) -> Build? {
        builds[Entry(sourcePath: sourcePath, source: source)]
    }

    func keep(_ build: Build, of source: String, sourcePath: VaultPath) {
        let entry = Entry(sourcePath: sourcePath, source: source)
        if builds[entry] == nil { entriesByAge.append(entry) }
        builds[entry] = build
        while entriesByAge.count > Self.maximumBuildCount { builds[entriesByAge.removeFirst()] = nil }
    }
}
