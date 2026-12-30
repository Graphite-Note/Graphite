/**
 * File: LibraryFolderSpringLoading.swift
 * --------------------------------------
 * Layer: UI
 * Description: What the library's folder tile does under a drag held on it: it swells a little and, after a rest, opens.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import CoreGraphics
import GraphiteCore

/// The library's folders under a drag. The rest before one opens is the file list's (`FolderSpringLoading.delay`).
enum LibraryFolderSpringLoading {
    /// How large a targeted folder's picture is drawn, as Files draws one.
    static let targetedArtworkScale: CGFloat = 1.06

    /// Whether a folder held under a drag opens: not one the drag itself carries, which cannot be moved into itself.
    static func opens(_ folder: VaultPath, draggedRawPaths: Set<String>) -> Bool {
        !draggedRawPaths.contains(folder.rawValue)
    }
}
