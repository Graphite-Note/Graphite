/**
 * File: LinkPreviewBlocks.swift
 * -----------------------------
 * Layer: UI
 * Description: The blocks of a link's preview, stacked as the reading view stacks them: the body of Page Preview's card and of
 *              the preview a long press on a link shows above its menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a link's preview shows of the note, its section or block, or the image, as the reading view draws an embed of the link.
struct LinkPreviewBlocks: View {
    let content: LinkPreviewContent
    let root: URL
    let textSize: Double
    let navigate: (String, Bool) -> Void
    let scrollToHeading: (String) -> Void
    let openPDF: (VaultPath, Int) -> Void
    @Environment(\.baseEmbedContext) private var baseContext

    var body: some View {
        VStack(alignment: .leading, spacing: ReadingBlocksView.blockSpacingPoints) {
            ReadingBlocksView(blocks: content.blocks, root: root, textSize: textSize, navigate: navigate, scrollToHeading: scrollToHeading,
                              openPDF: openPDF, updateProperties: nil)
        }
        .laidOutFromTheRight(content.runsFromRightToLeft)
        // The bases of the note previewed are about that note, not the one with the link.
        .environment(\.baseEmbedContext, baseContext?.context(ofNoteEmbeddedAt: content.path))
        // A preview is a glance at the note: its frames show their boxes, never a live page.
        .environment(\.webFramePresentation, .placeholder)
    }
}
