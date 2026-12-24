/**
 * File: LivePreviewFormulaDefinitions.swift
 * -----------------------------------------
 * Layer: UI
 * Description: The macros a note's formulas define, as Live Preview draws the formulas after them: read again only
 *              once an edit of a definition is finished.
 *
 * Authors: Bahey Shalash
 * Version: 0.0
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

/// What the formulas of the note being edited define. An edit elsewhere moves them and reads nothing. An edit of a definition
/// is taken in once the cursor has left that formula: until then what it defines may be half written, and drawing every
/// formula that uses it again at each key would show it broken and cost the time of all of them.
struct LivePreviewFormulaDefinitions {
    /// What the formulas are drawn with, where it is in the text as it is now.
    private(set) var known = NoteFormulaDefinitions.none
    /// Whether an edit since the last reading may have changed what is defined.
    private(set) var areStale = false

    /// Follows the text to `source`. `edit` is what changed, nil for another text; `foundBlocksAgain` tells that it may
    /// have changed what other lines are, as a fence or a comment opened above a definition does.
    mutating func follow(_ edit: CharacterEdit?, sourceBeforeEdit: NSString, source: NSString, foundBlocksAgain: Bool) {
        if let edit, sourceBeforeEdit.length + edit.changeInLength == source.length, NSMaxRange(edit.editedRange) <= source.length,
           NSMaxRange(edit.replacedRange) <= sourceBeforeEdit.length {
            areStale = areStale || known.touchesFormula(in: edit.replacedRange)
                || NoteFormulaDefinitions.mayDefine(in: source, range: source.lineRange(for: edit.editedRange))
                || NoteFormulaDefinitions.mayDefine(in: sourceBeforeEdit, range: sourceBeforeEdit.lineRange(for: edit.replacedRange))
            if !known.isEmpty { known.moveRanges { range in TextRangeMapping.coveringRange(range, through: edit) } }
            guard foundBlocksAgain else { return }
        }
        areStale = areStale || !known.isEmpty || NoteFormulaDefinitions.mayDefine(in: source, range: NSRange(location: 0, length: source.length))
    }

    /// Whether `selection` is where definitions are written: in a formula that has some, on a line with one, or in a block with
    /// one, such as a formula over several lines.
    func areWritten(at selection: NSRange, in source: NSString, blockRanges: [NSRange]) -> Bool {
        guard NSMaxRange(selection) <= source.length else { return true }
        if known.touchesFormula(in: selection) || NoteFormulaDefinitions.mayDefine(in: source, range: source.lineRange(for: selection)) { return true }
        return blockRanges.contains { blockRange in
            blockRange.location <= NSMaxRange(selection) && selection.location < NSMaxRange(blockRange) && NSMaxRange(blockRange) <= source.length
                && NoteFormulaDefinitions.mayDefine(in: source, range: blockRange)
        }
    }

    /// Reads the definitions of `source`, and gives the lines whose formulas are drawn otherwise with them.
    mutating func read(_ source: NSString) -> [NSRange] {
        let earlierDefinitions = known
        known = NoteFormulaDefinitions(noteText: source)
        areStale = false
        return known.lines(of: source, changedSince: earlierDefinitions)
    }

    /// `block` with the macros it needs of the formulas before `location`, where it starts.
    func block(_ block: LivePreviewBlock, at location: Int) -> LivePreviewBlock {
        block.drawn(with: known.macros(neededBy: block.markdown, before: location))
    }
}

extension LivePreviewEnvironment {
    /// The same for a block whose formulas know what `formulaDefinitions` holds.
    func with(_ formulaDefinitions: FormulaDefinitionReading) -> LivePreviewEnvironment {
        var environment = self
        environment.formulaDefinitions = formulaDefinitions
        return environment
    }
}

extension MarkdownEditorStyling {
    /// So many lines are not restyled one by one, each with a layout of its own.
    private static let maximumLinesRestyledAlone = 30

    /// Whether what the note defines changed and can be taken in: the selection is not where it is being written.
    private func canReadFormulaDefinitions(in textView: any MarkdownStyledTextView) -> Bool {
        guard textState.formulaDefinitions.areStale, canStyle(textView) else { return false }
        return !revealsMarkupAtSelection || !textState.formulaDefinitions.areWritten(at: textView.styledSelection, in: textState.source,
                                                                                     blockRanges: textState.blockEntries.map(\.range))
    }

    /// Takes in what the note defines before all of it is styled.
    func readFormulaDefinitionsBeforeStylingEverything(in textView: any MarkdownStyledTextView) {
        guard canReadFormulaDefinitions(in: textView) else { return }
        _ = textState.readFormulaDefinitions()
        renderedBlocks.forgetHeights(ofBlocksNotIn: textState.blockEntries)
    }

    /// Takes in what the note defines once its definitions are written, and draws the formulas again that use a name which now
    /// stands for something else. Returns whether any text was restyled.
    @discardableResult
    func restyleFormulasOfChangedDefinitions(in textView: any MarkdownStyledTextView) -> Bool {
        guard canReadFormulaDefinitions(in: textView) else { return false }
        let lines = textState.readFormulaDefinitions()
        renderedBlocks.forgetHeights(ofBlocksNotIn: textState.blockEntries)
        guard lines.count <= Self.maximumLinesRestyledAlone else {
            restyleEverything(in: textView)
            return true
        }
        // A formula on several lines is one block, which is restyled whole.
        let blockRanges = textState.blockEntries.map(\.range)
        for range in RevealedMarkupChange.merged(lines.map { line in UnstyledEdit.extended(line, toBlocks: blockRanges) }) { restyle(range, in: textView) }
        return !lines.isEmpty
    }
}
