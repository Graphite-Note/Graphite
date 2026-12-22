/**
 * File: MathSnippetReadingTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Reading LaTeX Suite's snippet files, regular expressions and settings, and what is left out of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
import GraphiteTestSupport
import JavaScriptCore
import os
import XCTest
@testable import GraphiteCore

@MainActor
final class MathSnippetReadingTests: XCTestCase {
    private func collection(_ snippets: String, variables: String = "") -> MathSnippetCollection {
        MathSnippetCollection(snippetSources: [MathSnippetSource(name: "snippets", text: snippets)], variableSources: [MathSnippetSource(name: "variables", text: variables)])
    }

    // MARK: Files

    func testLaTeXSuitesOwnSnippetsAreAllRead() {
        let defaults = LaTeXSuiteFiles.defaults
        let collection = collection(defaults.snippets, variables: defaults.variables)
        XCTAssertEqual(collection.problems, [])
        XCTAssertGreaterThan(collection.snippetCount, 190)
        XCTAssertEqual(collection.variables.map(\.name), ["${GREEK}", "${SYMBOL}", "${MORE_SYMBOLS}", "${ACCENT}"])
    }

    func testCommentsTrailingCommasAndEveryKindOfStringAreRead() {
        let source = #"""
        // Snippets of two lectures
        export default [
            {trigger: 'a1', replacement: `\\alpha`, options: "mA"}, /* the first, [with] {brackets} */
            {"trigger": "a2", "replacement": "\\be" + "ta", "options": "mA", priority: -1.5,},
            [{trigger: "a3", replacement: String.raw`\gamma`, options: "mA"},],
            {trigger: /a[/,\]]4/, replacement: "\u0078", options: "mA", description: "A regular \"expression\""},
        ];
        """#
        let collection = collection(source)
        XCTAssertEqual(collection.problems, [])
        XCTAssertEqual(collection.snippets.map(\.replacement), [.template("x"), .template("\\alpha"), .template("\\gamma"), .template("\\beta")])
        XCTAssertEqual(collection.snippets.map(\.priority), [0, 0, 0, -1.5])
        XCTAssertEqual(collection.snippets.first?.name, "A regular \"expression\"")
    }

    func testAnArrayWithoutExportIsRead() {
        XCTAssertEqual(collection("[{trigger: \"a\", replacement: \"b\", options: \"mA\"}]").snippetCount, 1)
    }

    func testASnippetThatCannotBeReadIsNamedAndTheOthersWork() {
        let source = #"""
        [
            {trigger: "good", replacement: "1", options: "mA"},
            {trigger: "noOptions", replacement: "1"},
            {trigger: "noReplacement", options: "mA"},
            {trigger: "(open", replacement: "1", options: "rmA"},
            {trigger: "inContext", replacement: "1", options: "mA", context: ({ctx}) => ctx.inMath()},
            {trigger: "onFunctionKey", replacement: "1", options: "m", triggerKey: "Ctrl-F5"},
            {trigger: "long", replacement: "${VISUAL}", options: "mv"},
            {trigger: makeTrigger("x"), replacement: "1", options: "mA", description: "Made by code"},
            {trigger: "alsoGood", replacement: "1", options: "mA"},
        ]
        """#
        let collection = collection(source)
        XCTAssertEqual(collection.snippets.map(\.name), ["alsoGood", "good"])
        XCTAssertEqual(collection.problems, [
            MathSnippetProblem(name: "noOptions", line: 3, reason: .missingField("options")),
            MathSnippetProblem(name: "noReplacement", line: 4, reason: .missingField("replacement")),
            MathSnippetProblem(name: "(open", line: 5, reason: .regularExpression("(?:(open)$")),
            MathSnippetProblem(name: "inContext", line: 6, reason: .needsObsidianEditor(field: "context")),
            MathSnippetProblem(name: "onFunctionKey", line: 7, reason: .keyNotAvailable("Ctrl-F5")),
            MathSnippetProblem(name: "long", line: 8, reason: .visualTriggerTooLong),
            MathSnippetProblem(name: "Made by code", line: 9, reason: .triggerIsCode)
        ])
    }

    func testABrokenElementDoesNotTakeTheNextOnesWithIt() {
        let collection = collection("[\n{trigger: \"a\" replacement: \"1\"},\n{trigger: \"b\", replacement: \"1\", options: \"mA\"}]")
        XCTAssertEqual(collection.snippets.map(\.name), ["b"])
        XCTAssertEqual(collection.problems.map(\.line), [2])
    }

    func testATextWithoutAListIsAProblemOfTheFile() {
        XCTAssertEqual(collection("hello").problems, [MathSnippetProblem(name: "snippets", line: nil, reason: .noList)])
    }

    /// The first function snippet makes the program, in a file of which only the beginning was written so far as well.
    func testAFileThatEndsAfterABackslashMakesAProgram() {
        for end in ["`\\", "/\\", "`${`\\", "\"\\"] {
            XCTAssertNotNil(MathSnippetProgram(source: "export default [];\nlet broken = " + end), end)
        }
    }

    /// Texts that are no JavaScript, or no snippets anyone wrote: a file of the vault is read whatever it holds.
    func testATextNoOneWroteAsASnippetFileIsReadWithoutACrash() {
        for argument in ["-Infinity", "1e99", "0.5"] {
            let snippet = "{trigger: \"a\", replacement: \"b\", options: \"mA\", excludedMacros: [{name: \"ce\", arguments: [\(argument)]}]}"
            XCTAssertEqual(collection("[\(snippet)]").snippetCount, 1, argument)
        }
        // Whether the first `/` divides decides whether the loop is in a comment between the two words.
        let loopBetweenKeywords = #"a /"/ export /* " while (z) */ default [{trigger: "a", replacement: "b", options: "mA"}]"#
        XCTAssertNotNil(MathSnippetProgram(source: loopBetweenKeywords))
        let nested = "export default [];\nlet nested = " + String(repeating: "`${", count: 100_000)
        XCTAssertNotNil(MathSnippetProgram(source: nested))
    }

    // MARK: Order

    func testPriorityThenTheLongestTriggerThenTheFilesOrder() {
        let source = #"[{trigger: "b", replacement: "1", options: "mA"}, {trigger: "ab", replacement: "2", options: "mA"}, "#
            + #"{trigger: "c", replacement: "3", options: "mA", priority: 1}, {trigger: "d", replacement: "4", options: "mA"}, "#
            + #"{trigger: /e/, replacement: "5", options: "mA"}]"#
        XCTAssertEqual(collection(source).snippets.map(\.replacement), [.template("3"), .template("5"), .template("2"), .template("1"), .template("4")])
    }

    // MARK: Regular expressions

    /// What JavaScript gives for the same pattern and text, by its specification.
    func testRegularExpressionsMatchAsInJavaScript() throws {
        let rows: [(pattern: String, flags: String, text: String, match: String?)] = [
            (#"\d+"#, "", "x12", "12"),
            // Only ASCII digits and letters are `\d` and `\w`.
            (#"\d"#, "", "٣", nil),
            (#"\w"#, "", "é", nil),
            (#"\bé"#, "", "aé", "é"),
            (#"a{,2}"#, "", "a{,2}", "a{,2}"),
            (#"_{(\d+)}"#, "", "x_{12}", "_{12}"),
            (#"[^\\]x"#, "", "\nx", "\nx"),
            (#"a$"#, "", "a\n", nil),
            (#"a$"#, "m", "a\nb", "a"),
            (#"A"#, "i", "a", "a"),
            (#"a.b"#, "", "a\nb", nil),
            (#"a.b"#, "s", "a\nb", "a\nb"),
            (#"[]"#, "", "a", nil),
            (#"[^]"#, "", "\n", "\n"),
            (#"(?<first_name>a)\k<first_name>"#, "", "aa", "aa"),
            (#"\/"#, "", "/", "/"),
            (#"[[]"#, "", "[", "["),
            (#"\s"#, "", "\u{FEFF}", "\u{FEFF}")
        ]
        for row in rows {
            let translation = try XCTUnwrap(MathSnippetPatternTranslation(source: row.pattern, flags: row.flags), row.pattern)
            let expression = try NSRegularExpression(pattern: translation.pattern, options: translation.options)
            let found = expression.firstMatch(in: row.text, range: NSRange(location: 0, length: (row.text as NSString).length))
            XCTAssertEqual(found.map { match in (row.text as NSString).substring(with: match.range) }, row.match, "/\(row.pattern)/\(row.flags) in \(row.text.debugDescription)")
        }
    }

    func testFinalCharactersNeverRuleOutAMatch() throws {
        func finals(_ pattern: String) throws -> MathSnippetFinalCharacters {
            try XCTUnwrap(MathSnippetPatternTranslation(source: "(?:\(pattern))$", flags: "")).finalCharacters
        }
        func holds(_ finals: MathSnippetFinalCharacters, _ character: Character) -> Bool { finals.contains(character.utf16.first ?? 0) }
        let digit = try finals(#"([A-Za-z])(\d)"#)
        XCTAssertTrue(holds(digit, "7"))
        XCTAssertFalse(holds(digit, "a"))
        let alternatives = try finals(#"([^\\])(exp|log|ln)"#)
        XCTAssertTrue(holds(alternatives, "p") && holds(alternatives, "g") && holds(alternatives, "n"))
        XCTAssertFalse(holds(alternatives, "x"))
        let optional = try finals(#"ab?"#)
        XCTAssertTrue(holds(optional, "a") && holds(optional, "b"))
        XCTAssertFalse(holds(optional, "c"))
    }

    // MARK: Settings

    private static let data = Data(#"{"snippets": "[]", "snippetsEnabled": true, "autofractionEnabled": false, "concealEnabled": false, "somethingNew": {"a": [1]}}"#.utf8)

    func testAMissingKeyHasLaTeXSuitesDefault() throws {
        let settings = try MathSnippetSettings(data: Self.data, defaults: LaTeXSuiteFiles.defaults)
        XCTAssertEqual(settings[.snippets], "[]")
        XCTAssertFalse(settings[.makesFractions])
        XCTAssertTrue(settings[.tabsOut])
        XCTAssertEqual(settings[.expandKey], "Tab")
        XCTAssertEqual(settings[.snippetVariables], LaTeXSuiteFiles.defaults.variables)
    }

    func testSavingWritesOnlyWhatChangedInObsidiansLayout() throws {
        let before = try MathSnippetSettings(data: Self.data, defaults: LaTeXSuiteFiles.defaults)
        var after = before
        after[.tabsOut] = false
        after[.snippets] = "[\n\t{trigger: \"a\"}]"
        let written = String(decoding: try after.mergedData(existingData: Self.data, changedFrom: before), as: UTF8.self)
        XCTAssertEqual(written, """
        {
          "snippets": "[\\n\\t{trigger: \\"a\\"}]",
          "snippetsEnabled": true,
          "autofractionEnabled": false,
          "concealEnabled": false,
          "somethingNew": {"a": [1]},
          "taboutEnabled": false
        }
        """)
        XCTAssertEqual(try MathSnippetSettings(data: Data(written.utf8), defaults: LaTeXSuiteFiles.defaults), after)
    }

    func testSettingsOfVersionOneEightAreRead() throws {
        let old = Data(#"{"basicSettings": {"taboutEnabled": false}, "rawSettings": {"forceMathLanguages": "tex"}, "snippets": "[]"}"#.utf8)
        let settings = try MathSnippetSettings(data: old, defaults: LaTeXSuiteFiles.defaults)
        XCTAssertFalse(settings[.tabsOut])
        XCTAssertEqual(settings[.mathCodeLanguages], "tex")
        XCTAssertEqual(settings[.snippets], "[]")
    }

    // MARK: Keys

    func testKeysAreReadAsLaTeXSuiteWritesThem() {
        XCTAssertEqual(MathSnippetKey(written: "shift-Tab"), .shiftTab)
        XCTAssertEqual(MathSnippetKey(written: "Space"), MathSnippetKey(character: " "))
        XCTAssertEqual(MathSnippetKey(written: "-"), MathSnippetKey(character: "-"))
        XCTAssertEqual(MathSnippetKey(written: "Ctrl--")?.name, "Ctrl--")
        XCTAssertEqual(MathSnippetKey(written: "Mod-Enter")?.isAvailable, false)
        XCTAssertNil(MathSnippetKey(written: "Hyper-a"))
    }

    // MARK: Slow patterns

    /// Each pattern had a tenth of a second of its own, so thirty slow ones held one key for three seconds.
    func testSlowPatternsShareOneTimeLimitAndAQuickOneAfterThemStillExpands() {
        let slowSnippets = (0..<30).map { number in "{trigger: /(a+)+\(number)?bx/, replacement: \"slow\", options: \"mA\"}," }.joined(separator: "\n")
        let source = "[" + slowSnippets + #"{trigger: /!x/, replacement: "\\done", options: "mA"}]"#
        let clock = SteppingClock(step: .microseconds(30))
        let typist = MathSnippetTypist("$" + String(repeating: "a", count: 28) + "!¦$", snippets: source, now: clock.now)
        XCTAssertEqual(typist.problems, [])
        XCTAssertEqual(typist.type("x"), "$" + String(repeating: "a", count: 28) + "\\done¦$")
        XCTAssertGreaterThan(clock.elapsed, .milliseconds(100), "the first pattern uses up the time of all")
        XCTAssertLessThan(clock.elapsed, .milliseconds(150), "and each of the others gets a millisecond")
    }

    /// A clock that goes on by the same step each time it is read, so a test does not depend on how fast the Mac is.
    private final class SteppingClock: Sendable {
        private let step: Duration
        private let readings = OSAllocatedUnfairLock(initialState: 0)

        init(step: Duration) { self.step = step }

        var elapsed: Duration { step * readings.withLock { $0 } }

        @Sendable func now() -> Duration {
            step * readings.withLock { count in count += 1; return count }
        }
    }

    // MARK: Function snippets

    func testAFunctionThatThrowsOrNeverEndsInsertsNothingAndIsNamed() {
        let source = #"""
        [
            {trigger: "bad", replacement: () => { throw new Error("no") }, options: "mA"},
            {trigger: "slow", replacement: () => { let count = 0; while (true) count++; }, options: "mA"},
            {trigger: "loop", replacement: () => { for (;;) {} }, options: "mA"},
            {trigger: "odd", replacement: () => 3, options: "mA"},
            {trigger: "vault", replacement: () => app.vault.getName(), options: "mA"},
            {trigger: "good", replacement: () => "\\done", options: "mA"},
        ]
        """#
        let typist = MathSnippetTypist("$¦$", snippets: source)
        XCTAssertFalse(typist.hasJavaScriptContext)
        XCTAssertEqual(typist.type("bad slow loop odd vault good"), "$bad slow loop odd vault \\done¦$")
        XCTAssertTrue(typist.hasJavaScriptContext)
        XCTAssertEqual(typist.problems.map(\.name), ["bad", "slow", "loop", "odd", "vault"])
        XCTAssertEqual(typist.problems.map(\.line), [2, 3, 4, 5, 6])
        XCTAssertEqual(typist.problems[0].reason, .functionFailed("Error: no"))
        XCTAssertEqual(typist.problems[1].reason, .functionTookTooLong)
        XCTAssertEqual(typist.problems[2].reason, .functionTookTooLong)
    }

    /// Without a check at the start of each function, the first three went on for hours, with the app waiting for them.
    func testAFunctionThatCallsItselfForTooLongIsStopped() {
        let source = #"""
        const choose = (n, k) => k === 0 || k === n ? 1 : choose(n - 1, k - 1) + choose(n - 1, k);
        function again(n) { try { other(n + 1) } catch (error) {} return other(n + 1); }
        function other(n) { return again(n + 1); }
        export default [
            {trigger: "choose", replacement: () => String(choose(60, 30)), options: "mA"},
            {trigger: "caught", replacement: () => again(0), options: "mA"},
            {trigger: "stubborn", replacement: () => { while (true) { try { while (true) {} } catch {} } }, options: "mA"},
            {trigger: "deep", replacement: () => { const ping = () => pong(), pong = () => ping(); return ping(); }, options: "mA"},
            {trigger: "good", replacement: () => String(choose(6, 3)), options: "mA"},
        ]
        """#
        let typist = MathSnippetTypist("$¦$", snippets: source)
        XCTAssertEqual(typist.type("choose caught stubborn deep good"), "$choose caught stubborn deep 20¦$")
        XCTAssertEqual(typist.problems.map(\.name), ["choose", "caught", "stubborn", "deep"])
        XCTAssertEqual(typist.problems.prefix(3).map(\.reason), [.functionTookTooLong, .functionTookTooLong, .functionTookTooLong])
    }

    /// The checks are put into the text of functions written in every way.
    func testTheProgramWithItsChecksIsJavaScript() throws {
        let ways = #"""
        const ways = [a => a, async (a) => await a, () => ({ a: 1 }), a => b => a + b, (a) => a ?? 1, () => /=>/.test("=>"), (a = () => 1) => a(), a =>
            // On the next line.
            a, (a) => { "use strict"; return a; }, function* (a) { yield a; }, function named() {}, async function () {}];
        let count = 0; const assigned = (a) => count = a, chosen = (a) => a ? 1 : 2; const last = a => a + 1
        const after = { function: 1, method(a) { return a; }, get value() { return 1; } }; after.function;
        export default [{trigger: "a", replacement: (match) => [ways.length, assigned(3), count, chosen(0), last(1), ways[0](7), ways[7](8)].join(","), options: "mA"}]
        """#
        for source in [LaTeXSuiteFiles.defaults.snippets, ways] {
            let context = try XCTUnwrap(JSContext())
            let body = try XCTUnwrap(MathSnippetProgram(source: source)).functionBody
            _ = context.objectForKeyedSubscript("Function")?.construct(withArguments: [body])
            XCTAssertNil(context.exception?.toString())
        }
        XCTAssertEqual(MathSnippetTypist("$¦$", snippets: ways).type("a"), "$12,3,3,2,2,7,8¦$")
    }

    func testAFunctionCanAnswerWithLaTeXSuitesNodesAndUseWhatItsFileDeclares() {
        let source = #"""
        const { tabstop_node, text_node, capture_node } = require("latex-suite");
        export default [
            {trigger: /(\d)vec/, replacement: (match) => [text_node("\\" + shout("v")), capture_node(0), tabstop_node(1, "x"), tabstop_node(2)], options: "mA"},
            {trigger: "names", replacement: (trigger) => Object.keys(require("latex-suite").snippetVariables).length + trigger, options: "mA"},
        ]
        function shout(text) { return text.toUpperCase(); }
        """#
        let typist = MathSnippetTypist("$¦$", snippets: source)
        XCTAssertEqual(typist.type("3vecy names"), "$\\V3y 4names¦$")
        // The second stop is where the cursor is, so Tab goes on to the end of the formula, as in LaTeX Suite.
        XCTAssertEqual(MathSnippetTypist("$¦$", snippets: source).type("3vecy⇥"), "$\\V3y$¦")
        XCTAssertEqual(typist.problems, [])
    }
}
