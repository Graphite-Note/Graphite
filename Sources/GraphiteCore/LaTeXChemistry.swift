/**
 * File: LaTeXChemistry.swift
 * --------------------------
 * Layer: Core
 * Description: Writes the simple chemical formulas of `\ce{…}` (mhchem) in the LaTeX the typesetter
 *              knows; any other `\ce` stays as its source.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// The part of mhchem's notation that is certain: elements and groups with their counts and charges (`SO4^2-`,
/// `[Fe(CN)6]^3-`, `Fe^{3+}`), amounts (`2H2O`, `1/2 O2`), isotopes (`^{227}_{90}Th`), states (`(aq)`), bonds (`C=O`),
/// the arrows `->`, `<-`, `<->` and `<=>` with text or formulas over and under them, `+` and `=` between spaces, gas and
/// precipitate arrows, and crystal water (`CuSO4*5H2O`). mhchem's meaning of a sign depends on what is around it, so
/// everything else, such as variables, oxidation numbers and commands, is refused rather than drawn wrong.
struct LaTeXChemistry {
    /// What stands before the position being read, which decides what a digit or a sign there means.
    private enum Preceding {
        /// The beginning, or an operator, an arrow or an opening bracket.
        case nothing
        /// Letters or a closing bracket, which take a count and a charge.
        case element
        case count
        case charge
        case bond
        case amount
        /// A state or an arrow for a gas, after which only a space goes on.
        case mark
        case space
    }

    private static let signs: Set<Character> = ["+", "-"]
    private static let arrows: [(written: [Character], command: String)] = [
        (["<", "-", ">"], "leftrightarrow"), (["<", "=", ">"], "rightleftharpoons"),
        (["-", ">"], "rightarrow"), (["<", "-"], "leftarrow"), (["→"], "rightarrow"),
    ]
    /// Gives a count or a charge the height it has beside a capital letter, whatever it stands beside.
    private static let scriptBase = "{\\vphantom{A}}"

    private let characters: [Character]
    private var position = 0
    private var output = ""
    private var preceding = Preceding.nothing
    /// Two formulas side by side, such as `A B`, have a space between them.
    private var hasPendingSpace = false
    private var hasPendingAmount = false
    private var openBrackets: [Character] = []
    private var lastElementIsOneSmallLetter = false

    /// `formula`, the argument of `\ce`, as LaTeX without `\ce`; nil when it is not one of the simple formulas.
    static func latex(for formula: ArraySlice<Character>) -> String? {
        var chemistry = LaTeXChemistry(formula)
        guard chemistry.walk(), !chemistry.output.isEmpty else { return nil }
        return "{" + chemistry.output + "}"
    }

    private init(_ formula: ArraySlice<Character>) {
        // mhchem reads the dashes a keyboard may type as a hyphen.
        characters = formula.map { character in "−–—‐".contains(character) ? "-" : character }
    }

    /// False at the first thing that is not read here.
    private mutating func walk() -> Bool {
        while position < characters.count {
            let character = characters[position]
            let isRead: Bool
            if character.isWhitespace {
                readSpaces()
                isRead = true
            } else if let arrow = Self.arrows.first(where: { arrow in characters[position...].starts(with: arrow.written) }) {
                isRead = readArrow(arrow.command, length: arrow.written.count)
            } else if character.isASCII, character.isLetter {
                isRead = readElement()
            } else if character.isASCII, character.isNumber {
                isRead = readNumber()
            } else {
                isRead = readSign(character)
            }
            guard isRead else { return false }
        }
        return openBrackets.isEmpty && preceding != .bond
    }

    private mutating func readSpaces() {
        while position < characters.count, characters[position].isWhitespace { position += 1 }
        switch preceding {
        case .nothing, .amount: break
        case .bond, .space, .element, .count, .charge, .mark:
            hasPendingSpace = true
            preceding = .space
        }
    }

    private func isAtSpaceOrEnd(_ offset: Int) -> Bool {
        offset >= characters.count || characters[offset].isWhitespace
    }

    /// Letters as they stand, upright. Small letters alone are a word over an arrow, or an electron; before a capital
    /// letter one is a variable amount (`n H2O`), which is slanted and not read here.
    private mutating func readElement() -> Bool {
        let nameStart = position
        while position < characters.count, characters[position].isASCII, characters[position].isLetter { position += 1 }
        let name = characters[nameStart..<position]
        if name == ["v"], preceding == .space, isAtSpaceOrEnd(position) { return writeGasOrPrecipitateArrow("\\downarrow ") }
        lastElementIsOneSmallLetter = false
        if characters[nameStart].isLowercase {
            guard preceding == .nothing || preceding == .space, name != ["v"], name.allSatisfy(\.isLowercase) else { return false }
            let nextOffset = characters[position...].firstIndex { character in !character.isWhitespace }
            if name.count == 1, let nextOffset, characters[nextOffset].isUppercase { return false }
            lastElementIsOneSmallLetter = name.count == 1
        }
        guard preceding != .mark else { return false }
        writeSpaceAndAmount()
        output += "\\mathrm{" + String(name) + "}"
        preceding = .element
        return true
    }

    /// A count after an element, or an amount before a formula: `2`, `0.5` or `1/2`.
    private mutating func readNumber() -> Bool {
        if preceding == .element {
            output += Self.scriptBase + "_{" + readDigits() + "}"
            preceding = .count
            return true
        }
        guard preceding == .nothing || preceding == .space else { return false }
        if hasPendingSpace { writeSpaceAndAmount() }
        var amount = readDigits()
        if position + 1 < characters.count, "./".contains(characters[position]), characters[position + 1].isASCII, characters[position + 1].isNumber {
            let isFraction = characters[position] == "/"
            position += 1
            let secondNumber = readDigits()
            amount = isFraction ? "\\tfrac{" + amount + "}{" + secondNumber + "}" : amount + "." + secondNumber
        }
        if position < characters.count, characters[position].isLowercase || "^_-+/.,".contains(characters[position]) { return false }
        output += amount
        hasPendingAmount = true
        preceding = .amount
        return true
    }

    private mutating func readDigits() -> String {
        let start = position
        while position < characters.count, characters[position].isASCII, characters[position].isNumber { position += 1 }
        return String(characters[start..<position])
    }

    private mutating func readSign(_ sign: Character) -> Bool {
        switch sign {
        case "+", "-", "=", "#":
            return readOperatorChargeOrBond(sign)
        case "^", "_":
            if preceding == .element || preceding == .count { return readScripts() }
            if sign == "^", preceding == .space, isAtSpaceOrEnd(position + 1) {
                position += 1
                return writeGasOrPrecipitateArrow("\\uparrow ")
            }
            return readIsotope()
        case "(", "[":
            return readState() || openBracket(sign)
        case ")", "]":
            guard openBrackets.popLast() == (sign == ")" ? "(" : "["),
                  preceding == .element || preceding == .count || preceding == .charge else { return false }
            output.append(sign)
            position += 1
            preceding = .element
            lastElementIsOneSmallLetter = false
            return true
        case ".", "*", "·", "•", "⋅":
            guard preceding != .nothing, preceding != .bond, preceding != .amount else { return false }
            position += 1
            while position < characters.count, characters[position].isWhitespace { position += 1 }
            guard position < characters.count, characters[position].isNumber || characters[position].isUppercase else { return false }
            output += "\\,\\mathord{\\cdot}\\,"
            hasPendingSpace = false
            preceding = .nothing
            return true
        default:
            return false
        }
    }

    /// `+` between spaces is an operator, right after an element its charge, and `-`, `=` and `#` between elements are bonds.
    private mutating func readOperatorChargeOrBond(_ sign: Character) -> Bool {
        position += 1
        switch preceding {
        case .nothing, .space, .amount:
            guard sign != "#", isAtSpaceOrEnd(position) else { return false }
            output += " \(sign) "
            hasPendingSpace = false
            hasPendingAmount = false
            preceding = .nothing
            return true
        case .element, .count:
            if sign == "+" || sign == "-" && endsCharge(at: position) {
                output += Self.scriptBase + "^{\(sign)}"
                preceding = .charge
                return true
            }
            guard !lastElementIsOneSmallLetter, position < characters.count,
                  characters[position].isUppercase || "([".contains(characters[position]) else { return false }
            output += sign == "#" ? "\\mathord{\\equiv}" : "\\mathord{\(sign)}"
            preceding = .bond
            return true
        case .charge, .bond, .mark:
            return false
        }
    }

    /// Whether a `-` that ends at `offset` is a charge, not a bond: nothing follows it that it could bind to.
    private func endsCharge(at offset: Int) -> Bool {
        isAtSpaceOrEnd(offset) || characters[offset] == "]" || stateEnd(from: offset) != nil
    }

    /// The count and the charge written after an element with `_` and `^`.
    private mutating func readScripts() -> Bool {
        guard characters[position] == "^" else {
            guard preceding == .element, let count = readScript(), count.allSatisfy(\.isNumber) else { return false }
            output += Self.scriptBase + "_{" + count + "}"
            preceding = .count
            return true
        }
        guard let charge = readScript(), let last = charge.last else { return false }
        output += Self.scriptBase + "^{" + charge + "}"
        if preceding == .element, position < characters.count, characters[position] == "_" {
            // Written this way around, the count stands right under the charge.
            guard let count = readScript(), count.allSatisfy(\.isNumber) else { return false }
            output += "_{" + count + "}"
        }
        preceding = .charge
        // After digits alone, more letters are an isotope's.
        return position >= characters.count || !(characters[position].isNumber || last.isNumber && characters[position].isLetter)
    }

    /// The digits and the sign after the `^` or `_` at `position`, with or without braces; nil when it holds anything else.
    private mutating func readScript() -> String? {
        let isCharge = characters[position] == "^"
        position += 1
        let isBraced = position < characters.count && characters[position] == "{"
        if isBraced { position += 1 }
        var script = readDigits()
        if isCharge, position < characters.count, Self.signs.contains(characters[position]) {
            guard isBraced || script.isEmpty || characters[position] == "+" || endsCharge(at: position + 1) else { return nil }
            script.append(characters[position])
            position += 1
        }
        if isBraced {
            guard position < characters.count, characters[position] == "}" else { return nil }
            position += 1
        }
        return script.isEmpty ? nil : script
    }

    /// The mass and the atomic number before an element, which end at the same place, right before it.
    private mutating func readIsotope() -> Bool {
        guard preceding == .nothing || preceding == .space else { return false }
        var numbers: [Character: String] = [:]
        while position < characters.count, let sign = "^_".first(where: { sign in sign == characters[position] }) {
            guard numbers[sign] == nil, let number = readScript(), number.allSatisfy(\.isNumber) else { return false }
            numbers[sign] = number
        }
        guard position < characters.count, characters[position].isUppercase else { return false }
        writeSpaceAndAmount()
        output += Self.scriptBase
        let width = numbers.values.map(\.count).max() ?? 0
        for sign in ["^", "_"] as [Character] {
            guard let number = numbers[sign] else { continue }
            let padding = String(repeating: "0", count: width - number.count)
            output += "\(sign){" + (padding.isEmpty ? "" : "\\hphantom{" + padding + "}") + number + "}"
        }
        output += "\\hspace{-1.5mu}"
        preceding = .nothing
        return true
    }

    private mutating func openBracket(_ bracket: Character) -> Bool {
        guard preceding != .mark else { return false }
        writeSpaceAndAmount()
        output.append(bracket)
        openBrackets.append(bracket)
        position += 1
        preceding = .nothing
        return true
    }

    /// A state of matter: `(s)`, `(aq)`.
    private mutating func readState() -> Bool {
        guard preceding != .nothing, preceding != .amount, preceding != .bond, let stateEnd = stateEnd(from: position) else { return false }
        output += "\\hspace{2mu}(\\mathrm{" + String(characters[(position + 1)..<(stateEnd - 1)]) + "})"
        position = stateEnd
        hasPendingSpace = false
        preceding = .mark
        return true
    }

    /// The end of a state that starts at `offset`; nil when none does.
    private func stateEnd(from offset: Int) -> Int? {
        guard offset < characters.count, characters[offset] == "(" else { return nil }
        let letters = characters[(offset + 1)...].prefix { character in character.isASCII && character.isLowercase }
        guard (1...3).contains(letters.count), letters.endIndex < characters.count, characters[letters.endIndex] == ")",
              isAtSpaceOrEnd(letters.endIndex + 1) else { return nil }
        return letters.endIndex + 1
    }

    private mutating func writeGasOrPrecipitateArrow(_ arrow: String) -> Bool {
        output += " " + arrow
        hasPendingSpace = false
        preceding = .mark
        return true
    }

    /// An arrow with what is written over and under it in brackets, formulas themselves.
    private mutating func readArrow(_ command: String, length: Int) -> Bool {
        position += length
        // `<-->`, `<=>>` and the like are arrows of their own.
        guard openBrackets.isEmpty, preceding != .bond, position >= characters.count || !"<>-=".contains(characters[position]) else { return false }
        var labels: [String] = []
        while labels.count < 2, position < characters.count, characters[position] == "[" {
            guard let labelEnd = characters[position...].firstIndex(of: "]") else { return false }
            let label = characters[(position + 1)..<labelEnd]
            guard let latex = label.isEmpty ? "" : label.elementsEqual("\\Delta") ? "\\Delta" : Self.latex(for: label) else { return false }
            labels.append(latex)
            position = labelEnd + 1
        }
        // A letter and a bracket here give the label another notation (`->T[heat]`).
        if labels.isEmpty, position + 1 < characters.count, characters[position].isLetter, characters[position + 1] == "[" { return false }
        output += Self.arrow(command, above: labels.first ?? "", below: labels.count > 1 ? labels[1] : "")
        hasPendingSpace = false
        hasPendingAmount = false
        preceding = .nothing
        return true
    }

    private static func arrow(_ command: String, above: String, below: String) -> String {
        guard command == "rightleftharpoons" else {
            guard !above.isEmpty || !below.isEmpty else { return " \\long\(command) " }
            return " \\x\(command)" + (below.isEmpty ? "" : "[" + below + "]") + "{" + above + "} "
        }
        var arrow = "\\rightleftharpoons "
        if !above.isEmpty { arrow = "\\overset{" + above + "}{" + arrow + "}" }
        if !below.isEmpty { arrow = "\\underset{" + below + "}{" + arrow + "}" }
        return " \\mathrel{" + arrow + "} "
    }

    /// What the next element is set apart by: from the formula before it, or from its amount.
    private mutating func writeSpaceAndAmount() {
        if hasPendingSpace { output += "\\ " }
        if hasPendingAmount { output += "\\," }
        hasPendingSpace = false
        hasPendingAmount = false
    }
}
