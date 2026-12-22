/**
 * File: LivePreviewBlockDropPlace.swift
 * -------------------------------------
 * Layer: UI
 * Description: Where something dropped on a table, a diagram or another block Live Preview draws goes: beside the block,
 *              not into its hidden source, on the Mac, the iPad and the iPhone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

enum LivePreviewBlockDropPlace {
    /// Where something dropped at `characterIndex` of `source` goes when a drawn block's source is there: after the block,
    /// or before a block it is dropped at the start of. Nil outside `drawnBlocks`, the blocks whose source is hidden, in
    /// note order, and on the properties.
    static func place(forDropAt characterIndex: Int, amongDrawnBlocks drawnBlocks: [LivePreviewBlockEntry], in source: NSString) -> Int? {
        guard let index = LivePreviewBlockLookup.index(ofElementContaining: characterIndex, in: drawnBlocks, range: \.range),
              drawnBlocks[index].block.kind != .frontmatter else { return nil }
        let blockRange = drawnBlocks[index].range
        guard characterIndex > blockRange.location else { return characterIndex }
        var contentsEnd = 0
        source.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: NSMaxRange(blockRange) - 1, length: 0))
        return contentsEnd
    }
}
