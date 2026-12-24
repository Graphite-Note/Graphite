/**
 * File: MathSymbols.swift
 * -----------------------
 * Layer: UI
 * Description: The common maths symbols of the iPhone's Aa panel, each the LaTeX it writes (`\alpha`, `\frac{}{}`), and
 *              the edit that puts one into a note at the cursor.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// One key of the Aa panel's maths row: what it shows, what VoiceOver says, and the LaTeX it writes. A symbol is a command
/// (`\alpha`) that takes the place of the selection; a template (`\frac{}{}`) opens braces around the selection and leaves
/// the cursor inside the first, where the next thing is typed; a script (`^{}`) opens its braces after the selected base.
struct MathSymbol: Equatable {
    enum Form: Equatable {
        /// A command with no argument, such as `\alpha` or `\leq`.
        case symbol(String)
        /// Text before and after the selection, the cursor after the selection: `\frac{` and `}{}`.
        case template(before: String, after: String)
        /// Text after the selection, which stays as it is, the cursor inside the braces: `^{` and `}` after a base.
        case script(opening: String, closing: String)
    }

    /// The key's face.
    let display: String
    /// What VoiceOver and the large content viewer say.
    let name: String
    let form: Form

    static let fraction = MathSymbol(display: "a/b", name: "Fraction", form: .template(before: "\\frac{", after: "}{}"))
    static let superscript = MathSymbol(display: "x²", name: "Superscript", form: .script(opening: "^{", closing: "}"))
    static let subscripted = MathSymbol(display: "x₂", name: "Subscript", form: .script(opening: "_{", closing: "}"))
    static let squareRoot = MathSymbol(display: "√", name: "Square Root", form: .template(before: "\\sqrt{", after: "}"))

    /// The row, in the order it is laid out: structures first, then the operators and relations, then the Greek letters
    /// maths uses most.
    static let row: [MathSymbol] = [
        fraction, superscript, subscripted, squareRoot,
        MathSymbol(display: "∑", name: "Sum", form: .symbol("\\sum")),
        MathSymbol(display: "∫", name: "Integral", form: .symbol("\\int")),
        MathSymbol(display: "∞", name: "Infinity", form: .symbol("\\infty")),
        MathSymbol(display: "≤", name: "Less Than or Equal", form: .symbol("\\leq")),
        MathSymbol(display: "≥", name: "Greater Than or Equal", form: .symbol("\\geq")),
        MathSymbol(display: "≠", name: "Not Equal", form: .symbol("\\neq")),
        MathSymbol(display: "≈", name: "Approximately", form: .symbol("\\approx")),
        MathSymbol(display: "→", name: "Arrow", form: .symbol("\\to")),
        MathSymbol(display: "±", name: "Plus or Minus", form: .symbol("\\pm")),
        MathSymbol(display: "×", name: "Times", form: .symbol("\\times")),
        MathSymbol(display: "·", name: "Dot", form: .symbol("\\cdot")),
    ] + greekLetters

    static let greekLetters: [MathSymbol] = [
        ("α", "Alpha", "alpha"), ("β", "Beta", "beta"), ("γ", "Gamma", "gamma"), ("δ", "Delta", "delta"), ("ε", "Epsilon", "epsilon"),
        ("θ", "Theta", "theta"), ("λ", "Lambda", "lambda"), ("μ", "Mu", "mu"), ("π", "Pi", "pi"), ("σ", "Sigma", "sigma"),
        ("φ", "Phi", "phi"), ("ω", "Omega", "omega"), ("Δ", "Capital Delta", "Delta"), ("Ω", "Capital Omega", "Omega"),
    ].map { display, name, command in MathSymbol(display: display, name: name, form: .symbol("\\" + command)) }
}

extension MathSymbol {
    /// The LaTeX the key writes, with its braces empty: `\frac{}{}`.
    var latex: String {
        switch form {
        case .symbol(let command): command
        case .template(let before, let after): before + after
        case .script(let opening, let closing): opening + closing
        }
    }

    /// The edit that writes the symbol over the selection (a command) or around it (a template). A command that ends in a
    /// letter gets a space after it when a letter follows, so `\alpha` before `x` does not become `\alphax`.
    func edit(in text: NSString, selection: NSRange) -> MarkdownTextEdit {
        switch form {
        case .symbol(let command):
            let nextRange = NSRange(location: NSMaxRange(selection), length: min(1, text.length - NSMaxRange(selection)))
            let next = nextRange.length == 0 ? "" : text.substring(with: nextRange)
            let needsSpace = next.unicodeScalars.first.map { scalar in CharacterSet.letters.contains(scalar) } ?? false
            let written = needsSpace ? command + " " : command
            return MarkdownTextEdit(range: selection, replacement: written,
                                    selectionAfter: NSRange(location: selection.location + command.utf16.count + (needsSpace ? 1 : 0), length: 0))
        case .template(let before, let after):
            let selected = text.substring(with: selection)
            return MarkdownTextEdit(range: selection, replacement: before + selected + after,
                                    selectionAfter: NSRange(location: selection.location + before.utf16.count + selected.utf16.count, length: 0))
        case .script(let opening, let closing):
            let selected = text.substring(with: selection)
            return MarkdownTextEdit(range: selection, replacement: selected + opening + closing,
                                    selectionAfter: NSRange(location: selection.location + selected.utf16.count + opening.utf16.count, length: 0))
        }
    }
}

/// The command a maths key has just written, until the next change made by hand: a letter typed right after it needs a space,
/// or `\alpha` and `x` read as `\alphax`, which no renderer knows. The space comes with the letter alone, since Obsidian draws
/// no `$\alpha $`.
struct WrittenMathCommand {
    private var command: String?

    /// Remembers the command `command` wrote before the cursor; any other command forgets it.
    mutating func remember(_ command: EditorCommand) {
        guard case .insertMath(let symbol) = command, case .symbol(let latex) = symbol.form else { return self.command = nil }
        self.command = latex
    }

    /// The letter typed at `range` with a space before it, when the key's command ends there. Whatever is typed, the
    /// command is an ordinary one from then on.
    mutating func typingEdit(replacing range: NSRange, with typed: String, in noteText: @autoclosure () -> NSString) -> MarkdownTextEdit? {
        guard let command else { return nil }
        self.command = nil
        let commandLength = (command as NSString).length
        guard range.length == 0, typed.count == 1, typed.unicodeScalars.allSatisfy(CharacterSet.letters.contains) else { return nil }
        let text = noteText()
        guard range.location >= commandLength, range.location <= text.length,
              text.substring(with: NSRange(location: range.location - commandLength, length: commandLength)) == command else { return nil }
        return MarkdownTextEdit(range: range, replacement: " " + typed,
                                selectionAfter: NSRange(location: range.location + 1 + (typed as NSString).length, length: 0))
    }
}
