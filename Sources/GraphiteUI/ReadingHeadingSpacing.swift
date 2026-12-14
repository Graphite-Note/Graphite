/**
 * File: ReadingHeadingSpacing.swift
 * ---------------------------------
 * Layer: UI
 * Description: The space the reading view leaves around a heading, as Obsidian's reading view does: 2.5 times the
 *              paragraph spacing above a heading that follows a paragraph, callout, code block, table or list
 *              (`--heading-spacing`, 40 px at 16 px text), the paragraph spacing above a heading under another heading,
 *              and the paragraph spacing under it. The note's blocks stand in a stack with one fixed gap, so a heading
 *              gets the rest as padding.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 14/12/2026
 */

import CoreGraphics

/// Measured 2026-12-12 with 17 pt text, the reading view left 17 points above a heading after a callout and 14 under a
/// heading, the stack's own gap, where Obsidian leaves 40 and 16 (Docs/Mac-UX-todo.md section 13).
struct ReadingHeadingSpacing: Equatable {
    /// The space above a heading after another kind of block, in text sizes: Obsidian's `--heading-spacing`.
    static let aboveInTextSizes: CGFloat = 2.5
    /// The space under a heading, and above one under another heading, in text sizes: Obsidian's `--p-spacing`.
    static let belowInTextSizes: CGFloat = 1

    /// The gap the stack around the blocks leaves between any two of them.
    let blockSpacing: CGFloat

    struct Padding: Equatable {
        var top: CGFloat = 0
        var bottom: CGFloat = 0
    }

    /// The padding each heading takes on top of the stack's gap, by block. The first block of the text gets none above
    /// it, and a heading under another heading only the paragraph spacing, as Obsidian collapses the margins between
    /// them. The properties are above the text, not in it: a heading under them is the text's first block, which left
    /// about 60 points between Add Property and a note's first heading (seen 2026-12-14).
    func extraPadding(around blocks: [RenderedBlock], textSize: CGFloat) -> [String: Padding] {
        let above = max(0, Self.aboveInTextSizes * textSize - blockSpacing)
        let paragraph = max(0, Self.belowInTextSizes * textSize - blockSpacing)
        var padding: [String: Padding] = [:]
        for (index, block) in blocks.enumerated() {
            guard case .heading = block else { continue }
            var headingPadding = Padding(bottom: paragraph)
            if index > 0 { headingPadding.top = Self.startsTheText(after: blocks[index - 1]) ? 0 : above }
            padding[block.id] = headingPadding
        }
        return padding
    }

    /// Whether a heading under `block` has no room added above it: under a heading, which leaves its own room under it,
    /// and under the properties, which stand above the text.
    private static func startsTheText(after block: RenderedBlock) -> Bool {
        if case .heading = block { return true }
        if case .properties = block { return true }
        return false
    }
}
