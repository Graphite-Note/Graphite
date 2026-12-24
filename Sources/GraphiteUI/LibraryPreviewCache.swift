/**
 * File: LibraryPreviewCache.swift
 * -------------------------------
 * Layer: UI
 * Description: The previews of library tiles shown a while ago, kept by file and version for scrolling back.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import CoreGraphics
import GraphiteCore
import GraphiteApple

/// A tile's preview as it is shown and kept: on the iPad and the iPhone with the note's page as a picture.
struct LibraryDrawnPreview {
    let preview: LibraryTilePreview
    var notePage: CGImage?
}

/// Previews by file and version, bounded by count and by the bytes of their decoded pixels;
/// `NSCache` also empties itself when the system is short of memory.
final class LibraryPreviewCache {
    /// A file at one modification date and size: an edited file gets a new preview.
    struct Key: Hashable {
        let path: VaultPath
        let modified: Date
        let size: Int

        init(entry: VaultEntry) {
            path = entry.path; modified = entry.modified; size = entry.size
        }
    }

    private final class Entry {
        let preview: LibraryDrawnPreview
        init(_ preview: LibraryDrawnPreview) { self.preview = preview }
    }

    private final class KeyBox: NSObject {
        let key: Key
        init(_ key: Key) { self.key = key }
        override var hash: Int {
            var hasher = Hasher()
            hasher.combine(key)
            return hasher.finalize()
        }
        override func isEqual(_ object: Any?) -> Bool { (object as? KeyBox)?.key == key }
    }

    private let cache = NSCache<KeyBox, Entry>()

    init(countLimit: Int, totalCostLimitBytes: Int) {
        cache.countLimit = countLimit
        cache.totalCostLimit = totalCostLimitBytes
    }

    func preview(for key: Key) -> LibraryDrawnPreview? { cache.object(forKey: KeyBox(key))?.preview }

    func store(_ preview: LibraryDrawnPreview, for key: Key) {
        // A file in the cloud gets its preview once it is downloaded; it is not remembered.
        if case .notDownloaded = preview.preview { return }
        cache.setObject(Entry(preview), forKey: KeyBox(key), cost: Self.costBytes(of: preview))
    }

    /// The memory a preview holds: its pictures' decoded pixels. A note's text is small
    /// beside them and is not counted.
    static func costBytes(of preview: LibraryDrawnPreview) -> Int {
        costBytes(of: preview.preview) + bytes(of: preview.notePage)
    }

    static func costBytes(of preview: LibraryTilePreview) -> Int {
        switch preview {
        case .picture(let image): bytes(of: image)
        case .note(_, let picture): bytes(of: picture)
        case .notDownloaded, .kindIcon: 0
        }
    }

    private static func bytes(of image: CGImage?) -> Int { image.map { image in image.bytesPerRow * image.height } ?? 0 }
}

extension LibraryTilePreview {
    /// False for a file not yet downloaded: its preview is made once it is, and is not cached (`LibraryPreviewCache.store`).
    var isFinal: Bool {
        switch self {
        case .picture, .note, .kindIcon: true
        case .notDownloaded: false
        }
    }
}
