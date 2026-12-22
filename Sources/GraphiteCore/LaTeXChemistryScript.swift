/**
 * File: LaTeXChemistryScript.swift
 * --------------------------------
 * Layer: Core
 * Description: The numbers and variables beside an element in a `\ce{…}`: its count, its charge and its oxidation number.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// What `_` or `^` after an element holds, as LaTeX. A digit is upright and a variable slanted (`H_{2n+2}`, `M^{n+}`), while a
/// word, a state and the numeral of an oxidation number are upright (`K_{eq}`, `H2O_{(l)}`, `Fe^{III}`).
struct LaTeXChemistryScript {
    let latex: String
    /// The numeral of an oxidation number, beside which the count stands instead of under it.
    var isOxidationNumber = false

    /// The count written as `text`; nil when it is not read here.
    init?(count text: String) {
        if let state = Self.state(text) {
            latex = "\\hspace{1mu}(\\mathrm{" + state + "})"
        } else if Self.isDigits(text) || Self.isFormula(text), text != "i" {
            latex = text
        } else {
            guard Self.isWord(text) else { return nil }
            latex = "\\mathrm{" + text + "}"
        }
    }

    /// The charge or the oxidation number written as `text`; nil when it is neither.
    init?(charge text: String) {
        let unsigned = text.first == "+" || text.first == "-" ? String(text.dropFirst()) : text
        if !unsigned.isEmpty, unsigned.allSatisfy({ character in "IVX".contains(character) }) {
            latex = String(text.prefix(text.count - unsigned.count)) + "\\mathrm{" + unsigned + "}"
            isOxidationNumber = true
        } else if text.hasPrefix("\\pm"), text.dropFirst(3).trimmingCharacters(in: .whitespaces) == "0" {
            latex = "\\pm 0"
            isOxidationNumber = true
        } else {
            let unsignedAtEnd = text.last == "+" || text.last == "-" ? String(text.dropLast()) : text
            // An `x` alone is a multiplication sign to mhchem.
            guard !text.isEmpty, text != "x", unsigned.isEmpty || Self.isDigits(unsigned) || Self.isDigits(unsignedAtEnd) || Self.isFormula(text)
            else { return nil }
            latex = text
        }
    }

    /// The letters of a state of matter in parentheses, `(s)` or `(aq)`, which are no variable; nil for anything else.
    private static func state(_ text: String) -> Substring? {
        guard text.first == "(", text.last == ")" else { return nil }
        let letters = text.dropFirst().dropLast()
        return (1...3).contains(letters.count) && letters.allSatisfy { letter in letter.isASCII && letter.isLowercase } ? letters : nil
    }

    private static func isDigits(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { character in character.isASCII && character.isNumber }
    }

    private static func isWord(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { character in character.isASCII && character.isLetter }
    }

    /// Small letters, none beside another, with digits, signs and parentheses: `n`, `2n+1`, `x-1`.
    private static func isFormula(_ text: String) -> Bool {
        var depth = 0
        var letterCount = 0
        var previousIsLetter = false
        for character in text {
            let isLetter = character.isASCII && character.isLowercase
            guard isLetter ? !previousIsLetter : character.isASCII && character.isNumber || "+-()".contains(character) else { return false }
            if isLetter { letterCount += 1 }
            if character == "(" { depth += 1 } else if character == ")" { depth -= 1 }
            guard depth >= 0 else { return false }
            previousIsLetter = isLetter
        }
        return letterCount > 0 && depth == 0
    }
}
