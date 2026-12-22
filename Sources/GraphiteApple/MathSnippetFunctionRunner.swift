/**
 * File: MathSnippetFunctionRunner.swift
 * -------------------------------------
 * Layer: Apple
 * Description: Runs the math snippets whose replacement is a JavaScript function, in a context of their own with a time limit.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
import JavaScriptCore
import GraphiteCore

/// The function snippets of one collection. The JavaScript context is made when the first
/// one fires. It has nothing but the language: no vault, no network, no page and no access
/// to the community plugins. A function that throws or takes too long inserts nothing, and
/// is reported once.
@MainActor
public final class MathSnippetFunctionRunner {
    /// How long one call may take, and how long reading the snippet file may.
    private static let callMilliseconds = 100, loadingMilliseconds = 1_000

    private let collection: MathSnippetCollection
    private let macroNames: () -> [String]
    private let reportProblem: (MathSnippetProblem) -> Void
    private var programs: JSValue?
    private var hasStarted = false
    private var reportedProblems: Set<String> = []

    /// Whether a JavaScript context exists; it does not before the first function snippet fires.
    public var hasContext: Bool { programs != nil }

    /// - Parameters:
    ///   - macroNames: The names of LaTeX's commands, read when the first function fires.
    ///   - reportProblem: Told once of each snippet that failed.
    public init(collection: MathSnippetCollection, macroNames: @escaping () -> [String], reportProblem: @escaping (MathSnippetProblem) -> Void) {
        self.collection = collection
        self.macroNames = macroNames
        self.reportProblem = reportProblem
    }

    /// What JavaScript answers, as JSON: the shape a result has, told apart in JavaScript,
    /// where the function's own objects are at hand.
    private struct Answer: Decodable {
        struct Node: Decodable {
            let kind: String
            var text: String?
            var index: Int?
            var name: String?
        }

        let kind: String
        var text: String?
        var nodes: [Node]?
    }

    /// Runs the function at `reference` with what triggered it.
    public func run(_ reference: MathSnippetCodeReference, _ input: MathSnippetFunctionInput) -> MathSnippetFunctionResult {
        startIfNeeded()
        guard let programs else { return .declined }
        do {
            let argument = String(decoding: try JSONEncoder().encode(Argument(input)), as: UTF8.self)
            let written = programs.invokeMethod("run", withArguments: [reference.scriptIndex, reference.elementPath, argument, Self.callMilliseconds])?
                .toString() ?? ""
            return result(of: try JSONDecoder().decode(Answer.self, from: Data(written.utf8)), reference: reference)
        } catch {
            report(.functionFailed(error.localizedDescription), of: reference)
            return .declined
        }
    }

    private func result(of answer: Answer, reference: MathSnippetCodeReference) -> MathSnippetFunctionResult {
        switch answer.kind {
        case "text": return .text(answer.text ?? "")
        case "template": return .template(answer.text ?? "")
        case "nodes": return .nodes((answer.nodes ?? []).map(Self.node))
        case "tookTooLong": report(.functionTookTooLong, of: reference)
        case "failed": report(.functionFailed(answer.text ?? ""), of: reference)
        default: break
        }
        return .declined
    }

    private static func node(_ node: Answer.Node) -> MathSnippetNode {
        switch node.kind {
        case "tabstop": .tabstop(index: node.index ?? 0, text: node.text ?? "")
        case "capture":
            if let name = node.name {
                .namedCapture(name: name, fallback: node.text ?? "")
            } else {
                .capture(index: node.index ?? 0, fallback: node.text ?? "")
            }
        default: .text(node.text ?? "")
        }
    }

    private func report(_ reason: MathSnippetProblem.Reason, of reference: MathSnippetCodeReference) {
        let problem = collection.problem(reason, of: reference)
        if reportedProblems.insert(problem.id).inserted { reportProblem(problem) }
    }

    /// What a function is called with, on its way to JavaScript: a text, or a match's parts.
    /// A group that took no part in the match is null here and `undefined` there.
    private struct Argument: Encodable {
        var text: String?
        var strings: [String?]?
        var index: Int?
        var input: String?
        var groups: [String: String?]?

        init(_ functionInput: MathSnippetFunctionInput) {
            switch functionInput {
            case .text(let text): self.text = text
            case .match(let strings, let index, let input, let groups):
                self.strings = strings
                self.index = index
                self.input = input
                self.groups = groups
            }
        }
    }

    private func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        guard let context = JSContext() else { return }
        context.name = "Math Snippets"
        context.evaluateScript(Self.runtime)
        guard let programs = context.objectForKeyedSubscript("graphiteMathSnippets"), !programs.isUndefined else { return }
        let variables = Dictionary(collection.variables.map { variable in (variable.name, variable.value) }, uniquingKeysWith: { _, last in last })
        programs.invokeMethod("prepare", withArguments: [variables, macroNames().map { name in "\\" + name }])
        for (index, source) in collection.sources.enumerated() {
            let program = MathSnippetProgram(source: source.text)
            let bodies = [program?.functionBody, program?.functionBodyWithCheckedLoops].map { body in body ?? "return [];" }
            let failure = programs.invokeMethod("load", withArguments: [index, bodies, Self.loadingMilliseconds])?.toString() ?? ""
            guard !failure.isEmpty else { continue }
            reportProblem(MathSnippetProblem(name: source.name, line: nil, reason: .functionFailed(failure)))
        }
        self.programs = programs
    }

    /// What a snippet file finds around it: `require("latex-suite")` with the parts of LaTeX
    /// Suite's interface that make a replacement. The parts that change Obsidian's editor
    /// do nothing.
    private static let runtime = #"""
    var window = globalThis;
    var console = { log() {}, warn() {}, error() {}, debug() {}, info() {} };
    var graphiteMathSnippets = (() => {
        const tooLong = {};
        const lists = [];
        let api = {}, deadline = 0, rounds = 0, isTimeUp = false;
        // Thrown again at every later check: a snippet's own `catch` would go on for another 256 rounds.
        globalThis.__graphiteTimeCheck = () => {
            if (isTimeUp || (++rounds % 256 === 0 && Date.now() > deadline)) { isTimeUp = true; throw tooLong; }
            return true;
        };
        globalThis.require = (name) => {
            if (name === "latex-suite") return api;
            throw new Error(`${name} is not available in Graphite`);
        };
        // `[a,, b]` has a hole, which the reader of the snippets does not count.
        const withoutHoles = (value) => Array.isArray(value) ? value.filter(() => true) : value;
        const within = (milliseconds, work) => { deadline = Date.now() + milliseconds; rounds = 0; isTimeUp = false; return work(); };
        const compiled = ([body, simplerBody]) => {
            try { return new Function(body); } catch { return new Function(simplerBody); }
        };
        class Node { constructor(description) { this.description = description; } }
        const describe = (output, isWritten) => {
            if (output === false) return { kind: "declined" };
            if (typeof output === "string") return { kind: isWritten ? "template" : "text", text: output };
            if (Array.isArray(output) && output.every((node) => node instanceof Node)) return { kind: "nodes", nodes: output.map((node) => node.description) };
            return { kind: "failed", text: "The function returned neither text nor false." };
        };
        const matchArray = (input) => {
            const present = (value) => value === null ? undefined : value;
            const match = input.strings.map(present);
            match.index = input.index;
            match.input = input.input;
            const names = Object.keys(input.groups);
            match.groups = names.length ? Object.fromEntries(names.map((name) => [name, present(input.groups[name])])) : undefined;
            return match;
        };
        return {
            prepare(snippetVariables, macros) {
                api = {
                    snippetVariables,
                    ALL_MACROS: Array.from(macros),
                    text_node: (text) => new Node({ kind: "text", text: String(text) }),
                    tabstop_node: (index, text = "") => new Node({ kind: "tabstop", index, text: String(text) }),
                    capture_node: (capture, text = "") => new Node(typeof capture === "number"
                        ? { kind: "capture", index: capture, text } : { kind: "capture", name: String(capture), text }),
                    addRawConcealMaps() {}, addMathlessMacros() {}, addUpdateHandler() {},
                };
            },
            load(index, bodies, milliseconds) {
                try {
                    const list = withoutHoles(within(milliseconds, compiled(bodies)));
                    lists[index] = Array.isArray(list) ? list.map(withoutHoles) : list;
                    return "";
                } catch (error) {
                    return error === tooLong ? "It took too long to read." : String(error);
                }
            },
            run(index, path, writtenArgument, milliseconds) {
                const argument = JSON.parse(writtenArgument);
                let answer;
                try {
                    const entry = Array.from(path).reduce((list, place) => list[place], lists[index]);
                    const replacement = entry.replacement;
                    answer = typeof replacement === "function"
                        ? describe(within(milliseconds, () => entry.replacement(argument.text === undefined ? matchArray(argument) : argument.text)), false)
                        : describe(replacement, true);
                } catch (error) {
                    answer = error === tooLong ? { kind: "tookTooLong" } : { kind: "failed", text: String(error) };
                }
                return JSON.stringify(answer);
            },
        };
    })();
    """#
}
