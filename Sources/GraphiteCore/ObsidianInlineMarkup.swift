/**
 * File: ObsidianInlineMarkup.swift
 * --------------------------------
 * Layer: Core
 * Description: Rewrites Obsidian's inline syntax for the reading view and Live Preview's rendered blocks.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import Foundation

/// Inline Obsidian syntax that Markdown renderers do not know, rewritten for the reading
/// view and Live Preview's rendered blocks: the pipeline that runs `ReadingMarkers`,
/// `ObsidianComments`, `ReadingInlineMarking`, `ReadingMathPreparation` and `ReadingEmphasisDelimiters` in order.
package enum ObsidianInlineMarkup {
    /// Rewrites color sections, highlights, tasks, math, and comments for display.
    /// - Parameter taskLocation: Where the task on a line of `markdown`, given by its index,
    ///   is in the note, when a tap on its checkbox can change the note there; nil draws
    ///   every checkbox as a picture.
    package static func preparedForReading(_ markdown: String, colorsEnabled: Bool, paletteHexByName: [String: String],
                                          taskLocation: ((_ lineIndex: Int, _ status: Unicode.Scalar) -> ReadingTasks.Location?)? = nil) -> String {
        var definitions = FormulaDefinitionReading()
        return preparedForReading(markdown, colorsEnabled: colorsEnabled, paletteHexByName: paletteHexByName, definitions: &definitions,
                                  taskLocation: taskLocation)
    }

    /// The same for a part of a note whose formulas use what the formulas before it define: `definitions`, to which those of
    /// `markdown` are added.
    package static func preparedForReading(_ markdown: String, colorsEnabled: Bool, paletteHexByName: [String: String],
                                          definitions: inout FormulaDefinitionReading,
                                          taskLocation: ((_ lineIndex: Int, _ status: Unicode.Scalar) -> ReadingTasks.Location?)? = nil) -> String {
        // The note's own marker characters are escaped first, so they are not read as
        // markers; `ObsidianMarkdownParser` restores them.
        let textWithoutComments = ReadingInlineMarking.removingBlockIdentifiers(
            from: ObsidianComments.removingComments(from: ReadingMarkers.escaping(markdown)))
        // A table written in HTML takes other lines as a Markdown table; the lines around it keep their indices.
        let textWithTables = HTMLTableSyntax.markdownTablesKeepingLineIndices(in: textWithoutComments)
        var text = ReadingInlineHTML.prepared(textWithTables.text)
        text = ReadingMathPreparation.displayMathInTableCellsMadeInline(text)
        // A comment removed here can join two lines; the lines that follow no longer have
        // the indices `taskLocation` knows them by, so no task is given a place.
        let keepsLines = taskLocation != nil && lineCount(of: textWithoutComments) == lineCount(of: markdown)
            && lineCount(of: text) == lineCount(of: textWithTables.text)
        let protected = ReadingMathPreparation.protectingMathKeepingLineIndices(in: text, definitions: &definitions)
        text = protected.text
        let lineIndices = textWithTables.lineIndices.map { indices in
            protected.lineIndices.compactMap { lineIndex in indices.indices.contains(lineIndex) ? indices[lineIndex] : nil }
        } ?? protected.lineIndices
        if colorsEnabled { text = ReadingInlineMarking.markingColors(in: text, paletteHexByName: paletteHexByName) }
        text = ReadingLinkTextStyles.marked(in: ReadingInlineMarking.markingHighlights(in: text))
        text = ReadingEmphasisDelimiters.joiningAtPunctuation(in: text)
        return ReadingInlineMarking.markingTasks(in: text,
                                                 lineIndices: keepsLines ? lineIndices : nil, taskLocation: taskLocation)
    }

    private static func lineCount(of text: String) -> Int {
        text.utf8.reduce(1) { count, byte in byte == UInt8(ascii: "\n") ? count + 1 : count }
    }
}
