/**
 * File: MathSnippetTyping.swift
 * -----------------------------
 * Layer: UI
 * Description: Math snippets in one note's editor: what a key does before the text view applies it, and the tabstops
 *              being filled in. The same on the Mac and iOS.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore
#if os(iOS)
import UIKit
#endif

/// What a snippet needs of the text view it is typed in.
@MainActor
struct MathSnippetEditor {
    let text: () -> NSString
    let selection: () -> NSRange
    /// Types a character as the keyboard does, a step of Undo apart from what follows.
    let type: (String) -> Void
    /// Makes an edit as one step of Undo.
    let perform: (MarkdownTextEdit) -> Void
    /// Puts the cursor there once Undo has taken back the edit that follows, whose text the system would leave selected.
    let placeCursorOnUndo: (Int) -> Void
    let select: (NSRange) -> Void
    let blockCheckpoint: (Int) -> MarkdownBlockCheckpoint
    let behavior: EditingBehavior
    let notePath: String?
    /// Whether the keyboard writes a sentence's first letter as a capital by itself.
    let capitalizesSentences: Bool
}

/// What a shortcut or a key of the keyboard bar does with the math snippets.
enum MathSnippetCommand: Equatable {
    case expand, nextTabstop, previousTabstop
    /// The Tab key a touch keyboard does not have, and Shift-Tab.
    case tab, backtab
    /// Shift-Return.
    case lineBreak

    /// What an editor command means to the snippets: a command made for them, or one a key
    /// they use brings; nil for the others.
    init?(_ command: EditorCommand) {
        if case .mathSnippet(let snippetCommand) = command {
            self = snippetCommand
        } else if case .outdent = command {
            self = .backtab
        } else if case .lineBreakInItem = command {
            self = .lineBreak
        } else {
            return nil
        }
    }
}

#if os(iOS)
/// Scribble writes in the editor as it does without the interaction.
final class MathSnippetScribbleDelegate: NSObject, UIScribbleInteractionDelegate {}
#endif

extension UndoManager {
    /// Ends the step of Undo the changes of this event belong to, so what follows is a step of its own.
    func beginStepOfItsOwn() {
        guard groupingLevel > 0 else { return }
        endUndoGrouping()
        beginUndoGrouping()
    }
}

/// The snippets being filled in in one editor, kept in place while the note changes. They are
/// moved when the next key asks for them, so nothing runs while no snippet is being filled in.
@MainActor
final class MathSnippetTyping {
    private struct Filling {
        var tabstops: MathSnippetTabstops
        /// The text the stops are places in.
        var text: NSString
        /// The key left to the text view since, which moves the stops without a look at the whole text.
        var expectedEdit: MarkdownTextEdit?
    }

    private var filling: Filling?
    /// What the editor shows for the formula at the cursor.
    let formulaHelp = MathSnippetFormulaHelp()

    #if os(iOS)
    /// For the interaction that tells whether Apple Pencil is writing, which keeps its defaults.
    let scribbleDelegate = MathSnippetScribbleDelegate()
    #endif

    #if os(macOS)
    /// Whether text that was not typed key by key is being put in the note: what an input method composed, or a paste.
    /// One pasted character looks like the key that types it.
    var isInsertingFinishedText = false
    #endif

    /// Whether Tab has somewhere to go.
    var isFillingIn: Bool { filling != nil }

    func forgetTabstops() { filling = nil }

    /// Answers a text change about to be made; false leaves it to the editor.
    func handleTyping(replacing range: NSRange, with replacement: String, in editor: MathSnippetEditor, library: MathSnippetLibrary) -> Bool {
        guard let engine = library.engine else {
            library.prepare()
            return false
        }
        let selection = editor.selection()
        guard let key = Self.key(replacing: range, with: replacement, selection: selection) else {
            // A paste or a correction: its edit is found when the next key comes.
            return false
        }
        if handle(key, in: editor, engine: engine, library: library) { return true }
        let cursorAfter = NSRange(location: range.location + replacement.utf16.count, length: 0)
        let edit = MarkdownTextEdit(range: range, replacement: replacement, selectionAfter: cursorAfter)
        if var filling {
            if let mirrored = filling.tabstops.mirrored(edit, in: filling.text) {
                editor.perform(mirrored.edit)
                keep(mirrored.tabstops, in: editor)
                return true
            }
            filling.expectedEdit = edit
            self.filling = filling
        }
        return false
    }

    /// Answers a key that reaches the editor as a command and not as typed text; false when
    /// it does nothing here.
    func handle(_ command: MathSnippetCommand, in editor: MathSnippetEditor, library: MathSnippetLibrary) -> Bool {
        guard let engine = library.engine else { return false }
        switch command {
        case .expand: return engine.expandKey.map { key in handle(key, in: editor, engine: engine, library: library) } ?? false
        case .tab: return handle(.tab, in: editor, engine: engine, library: library)
        case .backtab: return handle(.shiftTab, in: editor, engine: engine, library: library)
        case .lineBreak: return handle(.shiftEnter, in: editor, engine: engine, library: library)
        case .nextTabstop: return goToTabstop(backward: false, in: editor)
        case .previousTabstop: return goToTabstop(backward: true, in: editor)
        }
    }

    private func goToTabstop(backward: Bool, in editor: MathSnippetEditor) -> Bool {
        let selection = editor.selection()
        followText(editor.text(), selection: selection)
        guard let target = filling?.tabstops.selection(after: selection, backward: backward) else { return false }
        select(target, in: editor)
        return true
    }

    private func select(_ range: NSRange, in editor: MathSnippetEditor) {
        editor.select(range)
        guard var filling else { return }
        self.filling = filling.tabstops.follow(selection: range) ? filling : nil
    }

    /// The key a text change comes from: one character over the selection, or Backspace.
    static func key(replacing range: NSRange, with replacement: String, selection: NSRange) -> MathSnippetKey? {
        if replacement.isEmpty {
            return selection.length == 0 && range.length == 1 && NSMaxRange(range) == selection.location ? .backspace : nil
        }
        guard range == selection, replacement.count == 1 else { return nil }
        switch replacement {
        case "\t": return .tab
        case "\n": return .enter
        default: return MathSnippetKey(character: replacement)
        }
    }

    private func handle(_ key: MathSnippetKey, in editor: MathSnippetEditor, engine: MathSnippetEngine, library: MathSnippetLibrary) -> Bool {
        let text = editor.text(), selection = editor.selection()
        followText(text, selection: selection)
        let press = MathSnippetKeyPress(key: key, text: text, selection: selection, tabstops: filling?.tabstops, notePath: editor.notePath,
                                        indentUnit: editor.behavior.indentUnit, tabSize: editor.behavior.tabSize,
                                        capitalizesSentences: editor.capitalizesSentences)
        guard let response = engine.response(to: press, blockCheckpoint: editor.blockCheckpoint, runFunction: library.runFunction) else { return false }
        switch response {
        case .typeNormally: return false
        case .select(let range): select(range, in: editor)
        case .expand(let expansion):
            if let typed = expansion.typedFirst, !typed.isEmpty {
                editor.type(typed)
                editor.placeCursorOnUndo(selection.location + typed.utf16.count)
            }
            editor.perform(expansion.editAfterTyping(at: NSMaxRange(selection)))
            keep(expansion.tabstops, in: editor)
        }
        return true
    }

    private func keep(_ tabstops: MathSnippetTabstops?, in editor: MathSnippetEditor) {
        filling = tabstops.map { tabstops in Filling(tabstops: tabstops, text: NSString(string: editor.text())) }
    }

    /// Moves the stops past what changed since the last key, and drops them once the
    /// selection has left them.
    private func followText(_ text: NSString, selection: NSRange) {
        guard var filling else { return }
        if let edit = filling.expectedEdit, Self.explains(edit, theChangeFrom: filling.text, to: text) {
            filling.tabstops.moveForChange(of: edit.range, toLength: edit.replacement.utf16.count)
        } else if let (replacedRange, replacementRange) = TextDifference.changedRanges(from: filling.text, to: text) {
            // Undo takes a whole expansion back, and its stops with it.
            guard !filling.tabstops.areAll(inside: replacedRange) else { return self.filling = nil }
            filling.tabstops.moveForChange(of: replacedRange, toLength: replacementRange.length)
        }
        guard filling.tabstops.follow(selection: selection) else { return self.filling = nil }
        self.filling = Filling(tabstops: filling.tabstops, text: NSString(string: text))
    }

    private static func explains(_ edit: MarkdownTextEdit, theChangeFrom oldText: NSString, to newText: NSString) -> Bool {
        let length = edit.replacement.utf16.count, written = NSRange(location: edit.range.location, length: length)
        return newText.length == oldText.length - edit.range.length + length && NSMaxRange(written) <= newText.length
            && newText.substring(with: written) == edit.replacement
    }
}
