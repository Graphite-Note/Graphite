/**
 * File: MarkdownSessionMenuBlocks.swift
 * -------------------------------------
 * Layer: UI
 * Description: Inserting a block chosen from a menu into a note, with the cursor where it is filled in.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

extension MarkdownSession {
    /// Inserts a block chosen from a menu: below the selected text, which it must not
    /// replace, with the cursor where the block is filled in (the empty line of a formula or
    /// code block, a table's first cell) and the note taking the keyboard. Left after the
    /// block, typing went below it, and an empty formula drew as nothing.
    func insertBlockFromMenu(_ block: String) {
        let target = insertionTarget(for: NSRange(location: NSMaxRange(selection), length: 0))
        let blockEdit = Self.menuBlockEdit(block, in: target.text, after: target.range.location)
        // On the phone in Live Preview a table shows as its grid at once, its first cell taking the keyboard there.
        let edit = newTableCellEditing.gridInsertion(blockEdit, in: target.text, mode: viewMode)
        // Without a place to fill in, the editor leaves the cursor after the block, as it leaves it after any insertion.
        let fillsInPlace = EditorContextMenuContent.typingPlace(inBlock: block) != nil
        request(EditorInsertion(text: edit.replacement, range: edit.range, selectionAfter: fillsInPlace ? edit.selectionAfter : nil))
        startsEditingWhenShown = edit == blockEdit
    }

    /// The palette's Insert task: makes the line a task, as the menus' Task does, with the cursor still in its text. A line
    /// that is a task already is not ticked: a new task starts below it, as it does below the properties for a cursor in them.
    func insertTask() {
        let source = text as NSString
        guard let newTask = Self.newTaskEdit(in: source, selection: selection) else {
            if runsOnEachSelection(.task) { return }
            guard let edit = MarkdownEditing.edit(for: .task, in: source, selection: selection, indentUnit: "") else { return }
            return apply(edit)
        }
        apply(newTask)
    }

    /// The edit that starts a new task below the task at the end of `selection`, or below the properties for a cursor in
    /// them; nil elsewhere, where the line itself becomes the task.
    private static func newTaskEdit(in source: NSString, selection: NSRange) -> MarkdownTextEdit? {
        let frontmatterLength = FrontmatterLocator.length(in: source)
        var location = frontmatterLength, block = "- [ ] "
        if selection.location >= frontmatterLength {
            var lineStart = 0
            source.getLineStart(&lineStart, end: nil, contentsEnd: &location, for: NSRange(location: min(NSMaxRange(selection), source.length), length: 0))
            let line = source.substring(with: NSRange(location: lineStart, length: location - lineStart))
            guard let task = MarkdownListSyntax.listLine(line), task.taskStatus != nil else { return nil }
            block = task.quotePrefix + task.indentation + block
        }
        let range = NSRange(location: location, length: 0)
        let insertion = MarkdownBlockInsertion.text(inserting: block, into: source, replacing: range)
        let endOfBlock = MarkdownBlockInsertion.place(NSRange(location: block.utf16.count, length: 0), inBlock: block, inInsertion: insertion)
        return MarkdownTextEdit(range: range, replacement: insertion,
                                selectionAfter: endOfBlock?.shifted(by: location) ?? NSRange(location: location + insertion.utf16.count, length: 0))
    }

    /// The edit that puts a menu's block on lines of its own at `location` of `source`, after
    /// the frontmatter, with the cursor where the block is filled in, else after it. The slash
    /// commands make it on the note as it is once their `/query` is taken out (`SlashCommandEditRecorder`), and
    /// the iPhone's Add menu through `EditorCommand.insertTable`. A table gets an empty line
    /// before and after it where the text around has none: right after a list or a paragraph,
    /// its first line would continue them, and it would not be a table. So does a rule, which would make the paragraph
    /// above it a heading.
    nonisolated static func menuBlockEdit(_ block: String, in source: NSString, after location: Int) -> MarkdownTextEdit {
        let blockLocation = max(min(location, source.length), FrontmatterLocator.length(in: source))
        let range = NSRange(location: blockLocation, length: 0)
        let isRule = block == EditorContextMenuContent.horizontalRule
        let insertion = MarkdownBlockInsertion.text(inserting: isRule && blockLocation == 0 ? EditorContextMenuContent.horizontalRuleStartingANote : block,
                                                    into: source, replacing: range,
                                                    separatedByBlankLines: isRule || block == EditorContextMenuContent.tableBlock)
        let placeInInsertion = EditorContextMenuContent.typingPlace(inBlock: block).flatMap { place in
            MarkdownBlockInsertion.place(place, inBlock: block, inInsertion: insertion)
        }
        let selectionAfter = placeInInsertion?.shifted(by: blockLocation) ?? NSRange(location: blockLocation + insertion.utf16.count, length: 0)
        return MarkdownTextEdit(range: range, replacement: insertion, selectionAfter: selectionAfter)
    }
}
