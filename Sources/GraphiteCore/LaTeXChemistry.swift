/**
 * File: LaTeXChemistry.swift
 * --------------------------
 * Layer: Core
 * Description: Writes the chemical formulas of `\ce{…}` (mhchem) that are read here in the LaTeX the
 *              typesetter knows; any other `\ce` stays as its source.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// The part of mhchem's notation that is certain: elements and groups with their counts and charges (`SO4^2-`,
/// `[Fe(CN)6]^3-`, `Fe^{3+}`), oxidation numbers (`Fe^{II}`), amounts (`2H2O`, `1/2 O2`), isotopes (`^{227}_{90}Th`), states
/// (`(aq)`), bonds (`C=O`), the arrows `->`, `<-`, `<->` and `<=>` with text or formulas over and under them, `+` and `=`
/// between spaces, commas, gas and precipitate arrows, crystal water (`CuSO4*5H2O`), Greek letters, and small letters as
/// variables (`n H2O`, `C_nH_{2n+2}`) or before a name (`n-Butane`). mhchem's meaning of a sign depends on what is around it,
/// so everything else, such as `$…$` and other commands, is refused rather than drawn wrong.
struct LaTeXChemistry {
    /// What stands before the position being read, which decides what a digit or a sign there means.
    enum Preceding {
        /// The beginning, or an operator, an arrow or an opening bracket.
        case nothing
        /// Letters or a closing bracket, which take a count and a charge.
        case element
        case count
        case charge
        /// A numeral over an element, after which its count may still come.
        case oxidationNumber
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
    /// The hyphen of a name, `n-Butane`, which is shorter than a bond.
    static let hyphen = "\\text{-}"
    /// Gives a count or a charge the height it has beside a capital letter, whatever it stands beside.
    static let scriptBase = "{\\vphantom{A}}"

    let characters: [Character]
    var position = 0
    var output = ""
    var preceding = Preceding.nothing
    /// Two formulas side by side, such as `A B`, have a space between them.
    var hasPendingSpace = false
    var hasPendingAmount = false
    private var openBrackets: [Character] = []
    var lastElementIsOneSmallLetter = false
    var lastElementIsOneSmallGreekLetter = false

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
            } else if character == "\\" || Self.isLetter(character) {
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
        case .bond, .space, .element, .count, .charge, .oxidationNumber, .mark:
            hasPendingSpace = true
            preceding = .space
        }
    }

    private func isAtSpaceOrEnd(_ offset: Int) -> Bool {
        offset >= characters.count || characters[offset].isWhitespace
    }

    func isAtSpaceCommaOrEnd(_ offset: Int) -> Bool {
        isAtSpaceOrEnd(offset) || characters[offset] == "," || characters[offset] == ";"
    }

    func isAt(_ offset: Int, where condition: (Character) -> Bool) -> Bool {
        offset < characters.count && condition(characters[offset])
    }

    private mutating func readSign(_ sign: Character) -> Bool {
        switch sign {
        case "+", "-", "=", "#":
            return readOperatorChargeOrBond(sign)
        case "^", "_":
            if preceding == .element || preceding == .count || sign == "_" && preceding == .oxidationNumber { return readScripts() }
            if sign == "^", preceding == .space, isAtSpaceCommaOrEnd(position + 1) {
                position += 1
                return writeGasOrPrecipitateArrow("\\uparrow ")
            }
            return readIsotope()
        case "(", "[":
            return readState() || openBracket(sign)
        case ")", "]":
            guard openBrackets.popLast() == (sign == ")" ? "(" : "["),
                  [.element, .count, .charge, .oxidationNumber].contains(preceding) else { return false }
            output.append(sign)
            position += 1
            preceding = .element
            lastElementIsOneSmallLetter = false
            lastElementIsOneSmallGreekLetter = false
            return true
        case ",", ";":
            return readComma(sign)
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

    /// A comma, with more room after it when a space follows it outside brackets.
    private mutating func readComma(_ comma: Character) -> Bool {
        guard preceding != .nothing, preceding != .amount, preceding != .bond else { return false }
        position += 1
        let isSpaced = isAt(position, where: \.isWhitespace) && openBrackets.isEmpty
        while isAt(position, where: \.isWhitespace) { position += 1 }
        output += "\\mathord{\(comma)}\\hspace{\(isSpaced ? 6 : 3)mu}"
        hasPendingSpace = false
        preceding = .nothing
        return true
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
            if sign == "-", preceding == .element, isAt(position, where: Self.isDigit) { return readMassNumber() }
            if sign == "-", lastElementIsOneSmallGreekLetter { return writeHyphenOfName() }
            guard !lastElementIsOneSmallLetter, isNamePart(at: position), !isOrbitalAlone(at: position) else { return false }
            output += sign == "#" ? "\\mathord{\\equiv}" : "\\mathord{\(sign)}"
            preceding = .bond
            return true
        case .charge:
            return sign == "-" && lastElementIsOneSmallGreekLetter && writeHyphenOfName()
        case .oxidationNumber, .bond, .mark:
            return false
        }
    }

    /// The hyphen after a Greek letter, `\mu-Cl`, which was read.
    private mutating func writeHyphenOfName() -> Bool {
        guard isNamePart(at: position) else { return false }
        output += Self.hyphen
        preceding = .nothing
        return true
    }

    /// `C-14`, whose hyphen was read.
    private mutating func readMassNumber() -> Bool {
        output += Self.hyphen + readDigits()
        preceding = .charge
        lastElementIsOneSmallGreekLetter = false
        return !isAt(position) { character in Self.isLetter(character) || "\\-+.,^_".contains(character) }
    }

    /// `s`, `p`, `d` or `sp` and no more, which mhchem sets apart from a bond's other end.
    private func isOrbitalAlone(at offset: Int) -> Bool {
        let letters = characters[offset...].prefix(while: Self.isLetter)
        return ["s", "p", "d", "sp"].contains(String(letters))
    }

    /// Whether a `-` that ends at `offset` is a charge, not a bond: nothing follows it that it could bind to.
    private func endsCharge(at offset: Int) -> Bool {
        isAtSpaceCommaOrEnd(offset) || characters[offset] == "]" || stateEnd(from: offset) != nil
    }

    /// The count and the charge written after an element with `_` and `^`.
    private mutating func readScripts() -> Bool {
        guard characters[position] == "^" else {
            guard preceding != .count, let count = readScript().flatMap(LaTeXChemistryScript.init(count:)) else { return false }
            output += Self.scriptBase + "_{" + count.latex + "}"
            preceding = .count
            return true
        }
        guard let charge = readScript().flatMap(LaTeXChemistryScript.init(charge:)) else { return false }
        output += Self.scriptBase + "^{" + charge.latex + "}"
        if charge.isOxidationNumber {
            preceding = .oxidationNumber
            return true
        }
        if preceding == .element, isAt(position, where: { character in character == "_" }) {
            // Written this way around, the count stands right under the charge.
            guard let count = readScript().flatMap(LaTeXChemistryScript.init(count:)) else { return false }
            output += "_{" + count.latex + "}"
        }
        preceding = .charge
        // After digits alone, more letters are an isotope's.
        let endsInDigit = charge.latex.last?.isNumber == true
        return !isAt(position) { character in character.isNumber || endsInDigit && (Self.isLetter(character) || character == "\\") }
    }

    /// What the `^` or `_` at `position` holds: all in the braces after it, or digits or one small letter, and the sign of a charge.
    /// Nil when it holds nothing.
    private mutating func readScript() -> String? {
        let isCharge = characters[position] == "^"
        position += 1
        if isAt(position, where: { character in character == "{" }) {
            guard let end = characters[position...].firstIndex(of: "}") else { return nil }
            let script = String(characters[(position + 1)..<end])
            position = end + 1
            return script
        }
        var script = readDigits()
        if script.isEmpty, isAt(position, where: Self.isSmallLatinLetter) {
            script = String(characters[position])
            position += 1
        }
        if isCharge, isAt(position, where: Self.signs.contains) {
            if script.isEmpty || characters[position] == "+" || endsCharge(at: position + 1) {
                script.append(characters[position])
                position += 1
            } else if !lastElementIsOneSmallGreekLetter {
                return nil
            }
        }
        return script.isEmpty ? nil : script
    }

    /// The mass and the atomic number before an element, which end at the same place, right before it.
    private mutating func readIsotope() -> Bool {
        guard preceding == .nothing || preceding == .space else { return false }
        var numbers: [Character: String] = [:]
        while position < characters.count, let sign = "^_".first(where: { sign in sign == characters[position] }) {
            guard numbers[sign] == nil, let number = readScript(), !number.isEmpty, number.allSatisfy(\.isNumber) else { return false }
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
              isAtSpaceCommaOrEnd(letters.endIndex + 1) else { return nil }
        return letters.endIndex + 1
    }

    mutating func writeGasOrPrecipitateArrow(_ arrow: String) -> Bool {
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
            guard let latex = label.isEmpty ? "" : Self.latex(for: label) else { return false }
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
    mutating func writeSpaceAndAmount() {
        if hasPendingSpace { output += "\\ " }
        if hasPendingAmount { output += "\\," }
        hasPendingSpace = false
        hasPendingAmount = false
    }
}
