/**
 * File: MathSnippetTypist.swift
 * -----------------------------
 * Layer: Tests
 * Description: Types strokes into a note's text through the math snippet engine, as an editor would, without an editor.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore
import GraphiteFixtures

/// LaTeX Suite's own files as Graphite carries them.
enum LaTeXSuiteFiles {
    private static func text(_ name: String) -> String {
        let folder = FixtureFolders.repositoryRoot.appendingPathComponent("Sources/GraphiteUI/Resources/CommunityPluginRuntime/LaTeXSuite")
        do {
            return try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
        } catch {
            preconditionFailure("\(name) cannot be read: \(error)")
        }
    }

    static var defaults: MathSnippetDefaults { MathSnippetDefaults(snippets: text("default-snippets.js"), variables: text("default-snippet-variables.js")) }
    static var macroNames: [String] { text("macro-names.txt").split(separator: "\n").map(String.init) }
}

/// A note being typed in. In its texts `¦` is the cursor and `⟦…⟧` the selection; in the
/// strokes `⇥` is Tab, `⇤` Shift-Tab, `↵` Return, `⇧` Shift-Return, `⌫` Backspace and `↶` undo.
@MainActor
final class MathSnippetTypist {
    private(set) var text: String
    private(set) var selection: NSRange
    private(set) var tabstops: MathSnippetTabstops?
    private(set) var problems: [MathSnippetProblem] = []
    let engine: MathSnippetEngine
    /// Whether it types as on an iPhone, whose keyboard makes a sentence's first letter a capital.
    var capitalizesSentences = false
    private var runner: MathSnippetFunctionRunner?
    private var undoSteps: [(text: String, selection: NSRange)] = []

    /// - Parameters:
    ///   - snippets: The snippets' text; LaTeX Suite's own without one.
    ///   - now: The time the patterns are limited by; the real one without it.
    init(_ marked: String, snippets: String? = nil, now: (@Sendable () -> Duration)? = nil,
         settings adjust: (inout MathSnippetSettings) -> Void = { _ in }) {
        var settings = MathSnippetSettings(defaults: LaTeXSuiteFiles.defaults)
        if let snippets { settings[.snippets] = snippets }
        adjust(&settings)
        let collection = MathSnippetCollection(snippetSources: [MathSnippetSource(name: "snippets", text: settings[.snippets])],
                                               variableSources: [MathSnippetSource(name: "variables", text: settings[.snippetVariables])])
        var engine = MathSnippetEngine(collection: collection, settings: settings)
        if let now { engine.now = now }
        self.engine = engine
        (text, selection) = Self.read(marked)
        problems = collection.problems
        runner = MathSnippetFunctionRunner(collection: collection, macroNames: { LaTeXSuiteFiles.macroNames }, reportProblem: { [weak self] problem in self?.problems.append(problem) })
    }

    var hasJavaScriptContext: Bool { runner?.hasContext ?? false }

    private static func read(_ marked: String) -> (String, NSRange) {
        let source = marked as NSString
        let cursor = source.range(of: "¦")
        if cursor.location != NSNotFound { return (source.replacingCharacters(in: cursor, with: ""), NSRange(location: cursor.location, length: 0)) }
        let start = source.range(of: "⟦"), end = source.range(of: "⟧")
        precondition(start.location != NSNotFound && end.location != NSNotFound, "No cursor in \(marked)")
        let text = source.replacingCharacters(in: end, with: "") as NSString
        return (text.replacingCharacters(in: start, with: ""), NSRange(location: start.location, length: end.location - start.location - 1))
    }

    /// The text with its cursor or selection marked.
    var marked: String {
        let source = text as NSString
        guard selection.length > 0 else { return source.replacingCharacters(in: selection, with: "¦") }
        return source.replacingCharacters(in: selection, with: "⟦" + source.substring(with: selection) + "⟧")
    }

    @discardableResult
    func type(_ strokes: String) -> String {
        for stroke in strokes { press(stroke) }
        return marked
    }

    func undo() {
        guard let step = undoSteps.popLast() else { return }
        (text, selection) = step
        tabstops = nil
    }

    private func press(_ stroke: Character) {
        let key: MathSnippetKey, plainText: String
        switch stroke {
        case "⇥": (key, plainText) = (.tab, "\t")
        case "⇤": (key, plainText) = (.shiftTab, "")
        case "↵": (key, plainText) = (.enter, "\n")
        case "⇧": (key, plainText) = (.shiftEnter, "\n")
        case "⌫": (key, plainText) = (.backspace, "")
        case "↶": return undo()
        default: (key, plainText) = (MathSnippetKey(character: String(stroke)), String(stroke))
        }
        let press = MathSnippetKeyPress(key: key, text: text as NSString, selection: selection, tabstops: tabstops, notePath: "Notes/Analysis.md",
                                        capitalizesSentences: capitalizesSentences)
        switch engine.response(to: press, runFunction: { [runner] reference, input in runner?.run(reference, input) ?? .declined }) {
        case .select(let target):
            selection = target
            followSelection()
        case .expand(let expansion):
            if let typed = expansion.typedFirst {
                let cursor = NSMaxRange(selection)
                apply(MarkdownTextEdit(range: NSRange(location: cursor, length: 0), replacement: typed, selectionAfter: NSRange(location: cursor + 1, length: 0)))
                apply(expansion.editAfterTyping(at: cursor))
            } else {
                apply(expansion.edit)
            }
            tabstops = expansion.tabstops
        case .typeNormally, nil:
            if key == .shiftTab { return }
            if key == .backspace, selection.length == 0 {
                guard selection.location > 0 else { return }
                selection = NSRange(location: selection.location - 1, length: 1)
            }
            typePlainly(plainText)
        }
    }

    private func typePlainly(_ typed: String) {
        let edit = MarkdownTextEdit(range: selection, replacement: typed, selectionAfter: NSRange(location: selection.location + (typed as NSString).length, length: 0))
        if let mirrored = tabstops?.mirrored(edit, in: text as NSString) {
            apply(mirrored.edit)
            tabstops = mirrored.tabstops
        } else {
            apply(edit)
            tabstops?.moveForChange(of: edit.range, toLength: (typed as NSString).length)
        }
        followSelection()
    }

    private func apply(_ edit: MarkdownTextEdit) {
        undoSteps.append((text, selection))
        text = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        selection = edit.selectionAfter
    }

    private func followSelection() {
        if tabstops?.follow(selection: selection) == false { tabstops = nil }
    }
}
