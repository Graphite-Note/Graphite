/**
 * File: ReadingBelowTheText.swift
 * -------------------------------
 * Layer: UI
 * Description: Brings the reading view back to the note's end from the empty page below it. SwiftUI's lazy stack takes the
 *              blocks it has not made to be as high as those it has: a note with a big table or a long piece of code counted
 *              34,500 points where it has 18,600, and the End key or a quick drag of the scroll bar went to a page past its
 *              last word, where no block is made and so nothing corrects the count.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI

/// Counts how often the reading view was left without any block on screen, which its view then looks into. Observed, so
/// that the view hears of it: neither the scroll view nor the blocks report anything more once the page is empty.
@MainActor
@Observable
final class ReadingBlocksLoss {
    private(set) var count = 0

    func lostTheLastBlock() { count += 1 }
}

enum ReadingBelowTheText {
    /// The most blocks a note's stack makes at once to know how high they are, once the view was below its text: each says
    /// where it is at every step of a scroll. A longer note's stack stays lazy, and may count too much again.
    static let mostBlocksMadeAtOnce = 60

    /// Whether a view at `verticalOffset` without any block on screen is past the note's last one, and not at a cover or a
    /// title that fills the page above the first: it is at the end of all there is, or more than its own height down.
    static func isPast(verticalOffset: CGFloat, maximumVerticalOffset: CGFloat, height: CGFloat) -> Bool {
        verticalOffset > 1 && (verticalOffset >= maximumVerticalOffset - 1 || verticalOffset > height)
    }
}

/// The note's column of blocks, which makes those near the screen only: opening a note stays quick however long it is.
struct ReadingBlockStack<Blocks: View>: View {
    let makesEveryBlock: Bool
    @ViewBuilder let blocks: () -> Blocks

    var body: some View {
        if makesEveryBlock {
            VStack(alignment: .leading, spacing: ReadingBlocksView.blockSpacingPoints) { blocks() }
        } else {
            LazyVStack(alignment: .leading, spacing: ReadingBlocksView.blockSpacingPoints) { blocks() }
        }
    }
}
