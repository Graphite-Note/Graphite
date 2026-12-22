/**
 * File: ReadingWholeNoteCopy.swift
 * --------------------------------
 * Layer: UI
 * Description: The text of a whole note for a copy after Select All in the reading view on the Mac, where each block is a
 *              text of its own (`ReadingSelectAll` in MarkdownPreview.swift, which imports Textual).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// The text of a note as the reading view shows it: its paragraphs, headings, lists, tables, code, formulas, callouts,
/// embedded notes and footnotes. What is no text there, and is not drawn as selected, is left out: properties, pictures,
/// drawn diagrams, bases, players and the code blocks plugins draw; of a paragraph a plugin draws, the note's own text is
/// copied. A folded section or callout is copied with what it hides, as from the editor.
struct ReadingWholeNoteCopy {
    let root: URL
    let drawsCalloutLayouts: Bool
    /// Whether plugins draw their code blocks, which are shown as code otherwise.
    let pluginsDrawCodeBlocks: Bool

    /// The Markdown each text of the blocks is drawn from (`ReadingBlocksView`), in the order they are read.
    func markdownTexts(of blocks: [RenderedBlock]) -> [String] {
        blocks.flatMap { block -> [String] in
            switch block {
            case .markdown(_, let text), .displayMath(_, let text), .pluginSection(_, let text, _): [text]
            case .heading(_, let level, let text, _): [String(repeating: "#", count: level) + " " + text]
            case .callout(_, let type, let title, let folding, let body):
                (showsTitle(ofCalloutOfType: type, title: title, folding: folding) ? [title] : []) + markdownTexts(of: body)
            case .transclusion(_, _, _, let body): markdownTexts(of: body)
            case .footnotes(_, let notes): [notes.map(Self.listItem).joined(separator: "\n")]
            case .diagram(_, .unreadable(let source, _)): ["```mermaid\n" + source + "\n```"]
            case .pluginCodeBlock(_, let language, let source, _, _, _): pluginsDrawCodeBlocks ? [] : ["```" + language + "\n" + source + "\n```"]
            case .properties, .video, .webVideo, .audio, .pdf, .base, .baseFile, .missingEmbed, .missingSection, .image, .diagram,
                 .webFrame, .pictureRow, .documentCard: []
            }
        }
    }

    /// A callout laid out as its blocks alone has no title, nor has Notion's, whose icon stands for it (`CalloutView`).
    private func showsTitle(ofCalloutOfType type: String, title: String, folding: CalloutFolding) -> Bool {
        if drawsCalloutLayouts, CalloutLayout(type: type) != .box { return false }
        return !title.isEmpty && (folding != .notFoldable || CalloutIconTitle.emoji(in: title) == nil)
    }

    /// The footnote as an item of a numbered list, its further lines set in under it.
    private static func listItem(of footnote: RenderedFootnote) -> String {
        let marker = "\(footnote.number). "
        let indentation = String(repeating: " ", count: marker.count)
        let lines = footnote.text.split(separator: "\n", omittingEmptySubsequences: false)
        return marker + lines.enumerated().map { lineIndex, line in lineIndex == 0 || line.isEmpty ? String(line) : indentation + line }.joined(separator: "\n")
    }
}
