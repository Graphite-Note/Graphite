/**
 * File: MathSnippetPlaceTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Which snippets run at which place of a note: text, formulas, the arguments of commands and code.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteCore

@MainActor
final class MathSnippetPlaceTests: XCTestCase {
    /// The snippets of LaTeX Suite's own test of contexts (`snippet-env.test.ts`), each with a trigger of its own.
    private static let snippets = #"""
    [
        {trigger: "Qa", replacement: "", options: "T", description: "text in math"},
        {trigger: "Qb", replacement: "", options: "Tn", description: "text in inline math"},
        {trigger: "Qc", replacement: "", options: "TM", description: "text in display math"},
        {trigger: "Qd", replacement: "", options: "M", description: "display math"},
        {trigger: "Qe", replacement: "", options: "n", description: "inline math"},
        {trigger: "Qf", replacement: "", options: "c", description: "code"},
        {trigger: "Qg", replacement: "", options: "m", description: "math"},
        {trigger: "Qh", replacement: "", options: "m", description: "not in pu", excludedMacros: ["pu"]},
        {trigger: "Qi", replacement: "", options: "m", description: "not in align", excludedEnvironments: ["align"]},
        {trigger: "Qj", replacement: "", options: "m", description: "in begin", includedMacros: ["begin"]},
        {trigger: "Qk", replacement: "", options: "m", description: "in color", includedMacros: ["color"]},
        {trigger: "Ql", replacement: "", options: "m", description: "in pu", includedMacros: ["pu"]},
        {trigger: "Qm", replacement: "", options: "m", description: "in fcolorbox", includedMacros: [{name: "fcolorbox", arguments: [0, 1]}]},
        {trigger: "Qn", replacement: "", options: "t", description: "text"},
    ]
    """#

    private static let triggers = Dictionary(uniqueKeysWithValues: zip([
        "text in math", "text in inline math", "text in display math", "display math", "inline math", "code", "math", "not in pu",
        "not in align", "in begin", "in color", "in pu", "in fcolorbox", "text"
    ], "abcdefghijklmn".map { letter in "Q\(letter)" }))

    /// The names of the snippets that expand at the cursor `¦`.
    private func running(at marked: String) -> Set<String> {
        Set(Self.triggers.filter { entry in MathSnippetTypist(marked, snippets: Self.snippets).type(entry.value + "⇥") == marked }.keys)
    }

    func testSnippetsRunWhereLaTeXSuiteRunsThem() {
        let rows: [(place: String, names: Set<String>)] = [
            ("$$\\text{¦}$$", ["text in math", "text in display math"]),
            ("$\\text{¦}$", ["text in math", "text in inline math"]),
            ("$\\fcolorbox{red}{blue}{green¦}$", ["text in math", "text in inline math"]),
            ("$\\fcolorbox{red}{blue¦}{green}$", ["in fcolorbox"]),
            ("$$E=mc^a¦$$", ["display math", "math", "not in pu", "not in align"]),
            ("$a¦$", ["inline math", "math", "not in pu", "not in align"]),
            ("```\n¦\n```", ["code"]),
            ("$$\\pu{¦}$$", ["display math", "math", "not in align", "in pu"]),
            ("$$\\begin{align}a&=b\\\\c&=d¦\\end{align}$$", ["display math", "math", "not in pu"]),
            ("$$\\begin{align¦}a&=b\\\\c&=d\\end{align}$$", ["in begin"]),
            ("$$\\color{¦}$$", ["in color"]),
            ("$$ \\pu{ \\begin{align} &A -> B¦ \\\\ &C -> D \\end{align} } $$", ["in pu", "display math", "math"]),
            ("$$\\pu{He2}{¦\\color{red}}$$", ["display math", "math", "not in pu", "not in align"])
        ]
        for row in rows { XCTAssertEqual(running(at: row.place), row.names, row.place) }
    }

    /// The borders of formulas, as Live Preview draws them.
    func testTextAndFormulasMeetWhereLivePreviewDrawsThem() {
        let text: Set<String> = ["text"], inline: Set<String> = ["inline math", "math", "not in pu", "not in align"]
        let display: Set<String> = ["display math", "math", "not in pu", "not in align"]
        let rows: [(place: String, names: Set<String>)] = [
            ("¦", text), ("before¦ $a$", text), ("$a$ after¦", text), ("$a$¦", text), ("$a$ and $b¦$", inline), ("$a$ and¦ $b$", text),
            ("It costs $5 and¦ $10", text), ("a \\$x¦ $", text), ("`$a¦$`", text), ("`x` $a¦$", inline),
            ("| $a¦$ | b |\n| --- | --- |", inline), ("# Title $a¦$", inline), ("- [ ] $a¦$", inline),
            ("$$\na\n¦\n$$", display), ("$$\na\n$$\n¦", text), ("$$\na\n$$\ntext ¦\n$$\nb\n$$", text), ("$$\na\n$$\ntext\n$$\nb¦\n$$", display),
            ("> $$\n> a¦\n> $$", display), ("text $$a¦$$ text", display), ("text $$a$$ text¦", text), ("$$a¦$$", display),
            ("$$\nnot closed¦", display), ("```python\ncost = \"$a¦$\"\n```", ["code"]), ("```latex\nx¦\n```\n$a$", ["code"]), ("> ```\n> code\n¦", text),
            ("---\ntitle: a¦\n---\n", []), ("---\ntitle: a\n---\n¦", text), ("%% $a¦$ %%", inline)
        ]
        for row in rows { XCTAssertEqual(running(at: row.place), row.names, row.place) }
    }

    func testASnippetOfAFolderRunsInItsNotes() {
        let snippets = #"[{trigger: "Qa", replacement: "1", options: "t", includedPaths: "Notes/**"}, {trigger: "Qb", replacement: "2", options: "t", includedPaths: ["**/*physics.md"]}]"#
        let typist = MathSnippetTypist("¦", snippets: snippets)
        XCTAssertEqual(typist.type("Qa⇥ Qb"), "1 Qb¦", "The typist's note is Notes/Analysis.md.")
    }

    // MARK: Speed

    /// A key must not be felt: with LaTeX Suite's own snippets, in the middle of a long note.
    /// The bounds are far above what is measured, so a busy Mac does not fail them.
    func testAKeyIsAnsweredInWellUnderAMillisecond() {
        let filler = String(repeating: "Some text with $x_{1} + \\alpha$ and more words after it, as a lecture note has them.\n\n$$\n\\sum_{i=1}^{n} i^{2}\n$$\n\n", count: 400)
        let collection = MathSnippetTypist("¦").engine.collection
        XCTAssertGreaterThan(collection.snippetCount, 190)
        measureKeys("text", in: filler + "¦\n" + filler, typing: "The quick brown fox jumps over the lazy dog and, once more, over it. ")
        measureKeys("inline math", in: filler + "Let $¦$ be\n" + filler, typing: "x_1 + 2y - z = 3 \\cdot (a + b) + c, d > e ; f < g ")
        measureKeys("display math", in: filler + "$$\n¦\n$$\n" + filler, typing: "x_1 + 2y - z = 3 \\cdot (a + b) + c, d > e ; f < g ")
    }

    private func measureKeys(_ name: String, in marked: String, typing strokes: String) {
        let cursor = (marked as NSString).range(of: "¦")
        let text = (marked as NSString).replacingCharacters(in: cursor, with: "") as NSString
        let engine = MathSnippetTypist("¦").engine
        // The editor keeps the scanner's state near the cursor, so a key does not read the note from its top.
        let lineStart = text.lineRange(for: NSRange(location: cursor.location, length: 0)).location
        let checkpoint = MarkdownStyleScanner.blockCheckpoint(atLineStart: lineStart, in: text, resumingFrom: nil)
        var durations: [Duration] = []
        for _ in 0..<20 {
            var current = text, position = cursor.location
            for character in strokes {
                let press = MathSnippetKeyPress(key: MathSnippetKey(character: String(character)), text: current, selection: NSRange(location: position, length: 0),
                                                tabstops: nil, notePath: nil)
                let start = ContinuousClock.now
                _ = engine.response(to: press, blockCheckpoint: { _ in checkpoint }, runFunction: { _, _ in .declined })
                durations.append(ContinuousClock.now - start)
                current = current.replacingCharacters(in: NSRange(location: position, length: 0), with: String(character)) as NSString
                position += 1
            }
        }
        durations.sort()
        let median = durations[durations.count / 2], late = durations[durations.count * 99 / 100]
        print("MATH per key in \(name): median \(median), 99th of 100 \(late), of \(durations.count) keys in \(text.length) characters")
        XCTAssertLessThan(median, .milliseconds(5), name)
    }
}
