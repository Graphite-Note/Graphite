/**
 * File: FirstLetterSide.swift
 * ---------------------------
 * Layer: UI
 * Description: Puts a title, a callout or a footnote of the reading view on the side its first letter is read from, and lays
 *              a note of a vault set to "Right-to-left" out from the right.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import GraphiteCore
import SwiftUI

/// The reading view's texts find the side of each of their blocks themselves (`BlockDirection` in Textual). What Graphite
/// draws around a text, such as a heading's fold chevron, a callout's icon or a footnote's number, stands on the side of
/// that text: this lays it out in the direction of the text's first letter, across the whole width when that is not the
/// direction around it. A text without letters written from right to left, in a view that runs from left to right, is left
/// as it is and not read any further.
private struct FirstLetterSide: ViewModifier {
    /// The text as written in the note; its markup has no say.
    let markdown: String
    @Environment(\.layoutDirection) private var surroundingDirection

    private var ownDirection: LayoutDirection? {
        guard surroundingDirection == .rightToLeft || FirstLetterDirection.mayRunFromRightToLeft(markdown),
              let firstLetter = FirstLetterDirection(of: HeadingShownText.text(of: markdown)) else { return nil }
        let direction: LayoutDirection = firstLetter == .rightToLeft ? .rightToLeft : .leftToRight
        return direction == surroundingDirection ? nil : direction
    }

    func body(content: Content) -> some View {
        if let ownDirection {
            content.frame(maxWidth: .infinity, alignment: .leading).environment(\.layoutDirection, ownDirection)
        } else {
            content
        }
    }
}

extension EnvironmentValues {
    /// The side the open vault's notes are laid out from, as `laidOutFromTheRight` was told: that of a note's properties and
    /// bases, whichever side the callout around them runs from.
    @Entry var vaultSide: LayoutDirection = .leftToRight
}

extension View {
    /// Lays the view out from the side the first letter of `markdown` is read from.
    func startingFromTheSide(ofFirstLetterIn markdown: String) -> some View {
        modifier(FirstLetterSide(markdown: markdown))
    }

    /// Lays a note's content out from the right in a vault set to "Right-to-left"; what has a letter of its own still
    /// starts from that letter's side. The content is then as wide as the view around it, whose right edge it starts from.
    func laidOutFromTheRight(_ isFromTheRight: Bool) -> some View {
        frame(maxWidth: isFromTheRight ? .infinity : nil, alignment: .leading)
            .transformEnvironment(\.layoutDirection) { direction in if isFromTheRight { direction = .rightToLeft } }
            .transformEnvironment(\.vaultSide) { side in if isFromTheRight { side = .rightToLeft } }
    }
}

extension View {
    /// Lays out a sheet or a popover opened from a note or a base: a form of the app's own, whose English labels stand at the
    /// left whichever side the vault's notes are laid out from. A value still starts from its first letter's side.
    func laidOutAsAPanel() -> some View {
        environment(\.layoutDirection, .leftToRight).environment(\.vaultSide, .leftToRight)
            .writingDirection(strategy: .default).multilineTextAlignment(strategy: .default)
    }
}

/// What decides the side a block of a note is laid out from.
enum NoteBlockSide {
    /// The note's text, which finds its own side, and without a letter keeps that of what is around it.
    case text
    /// The vault, for a note's properties and bases, as in Obsidian.
    case vault
    /// Nothing: a picture, a PDF, a player or a diagram runs from left to right wherever it stands.
    case left
}

/// Lays a block that is not of the note's text out from its own side, also inside a callout that runs the other way. Text
/// without a letter reads from the vault's side too: in a vault from right to left `123 + 456` is drawn as `456 + 123`, as in
/// Obsidian and in the editor. The words in a property or a base keep the order of their own letters.
struct LaidOutFromItsSide: ViewModifier {
    let side: NoteBlockSide
    @Environment(\.layoutDirection) private var surroundingDirection
    @Environment(\.vaultSide) private var vaultSide

    private var ownDirection: LayoutDirection {
        switch side {
        case .text: surroundingDirection
        case .vault: vaultSide
        case .left: .leftToRight
        }
    }

    func body(content: Content) -> some View {
        if side == .text, vaultSide == .rightToLeft {
            content.writingDirection(strategy: .layoutBased)
        } else if side != .text, surroundingDirection == .rightToLeft || vaultSide == .rightToLeft {
            // A text field on the Mac starts from the left whatever the direction around it, unless it is told to follow it.
            content.environment(\.layoutDirection, ownDirection).writingDirection(strategy: .default)
                .multilineTextAlignment(strategy: ownDirection == .rightToLeft ? .layoutBased : .default)
        } else {
            content
        }
    }
}

/// The chevron of what folds in a note: it points along the text while folded, and down while open. Its symbol and its
/// turn both follow the direction the text runs in.
struct FoldChevron: View {
    let isOpen: Bool

    var body: some View {
        Image(systemName: "chevron.forward").rotationEffect(.degrees(isOpen ? 90 : 0))
    }
}

/// A footnote under the note: its number, on the side its text is read from.
struct ReadingFootnoteRow<FootnoteText: View>: View {
    let footnote: RenderedFootnote
    let textSize: Double
    @ViewBuilder let text: FootnoteText

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(footnote.number).").font(.system(size: textSize * 0.9).monospacedDigit()).foregroundStyle(.secondary)
                // The point after the number stands on the text's side too.
                .writingDirection(strategy: .layoutBased)
            text
        }
        .startingFromTheSide(ofFirstLetterIn: footnote.text)
    }
}

extension RenderedBlock {
    var side: NoteBlockSide {
        switch self {
        case .markdown, .pluginSection, .displayMath, .heading, .callout, .transclusion, .footnotes, .missingEmbed, .missingSection: .text
        case .properties, .base, .baseFile: .vault
        case .video, .webVideo, .audio, .pdf, .image, .pluginCodeBlock, .diagram, .webFrame, .pictureRow, .documentCard: .left
        }
    }
}

extension LivePreviewBlock.Kind {
    /// As `RenderedBlock.side`, for the blocks Live Preview draws; an embed tells it once it knows its file.
    var side: NoteBlockSide {
        switch self {
        case .table, .mathBlock, .callout, .htmlTable, .embed: .text
        case .frontmatter, .baseDefinition: .vault
        case .imageLine, .horizontalRule, .pluginCodeBlock, .mermaidDiagram, .webFrame: .left
        }
    }
}
