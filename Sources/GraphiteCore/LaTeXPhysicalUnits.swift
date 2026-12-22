/**
 * File: LaTeXPhysicalUnits.swift
 * ------------------------------
 * Layer: Core
 * Description: Writes the numbers with units of `\pu{…}` (mhchem) in the LaTeX the typesetter knows; any
 *              other `\pu` stays as its source.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// A number and its units as mhchem sets them: `123 kJ mol-1`, `1.2e3 m//s`, `9.81 m/s^2`, `5 +- 2 °C`. The number, its power of
/// ten and the units may each be left out. Anything else, such as `$…$`, an equation or braces, is refused rather than drawn wrong.
struct LaTeXPhysicalUnits {
    /// Units between two slashes, and whether they are more than one, which gives the slash beside them more room.
    private struct Group {
        var latex = ""
        var isCompound = false
    }

    private static let commandsInUnits: Set<String> = ["mu", "Omega", "alpha", "beta", "gamma", "lambda", "sigma", "ell"]

    private var source: LaTeXArgumentReader

    /// `quantity`, the argument of `\pu`, as LaTeX without `\pu`; nil when it is not read here.
    static func latex(for quantity: ArraySlice<Character>) -> String? {
        let characters = quantity.map { character in "−–".contains(character) ? "-" : character }
        var reading = LaTeXPhysicalUnits(source: LaTeXArgumentReader(characters: characters))
        guard reading.source.skipSpaces(), let number = reading.readNumbers() else { return nil }
        guard reading.source.skipSpaces() else { return "{" + number + "}" }
        guard let units = reading.readUnits(), !reading.source.skipSpaces() else { return nil }
        return "{" + number + (number.isEmpty ? "" : "\\ ") + units + "}"
    }

    // MARK: Numbers

    /// The number and those set beside it by `+-` or `-`; empty when the quantity begins with its units, and nil when a sign has no
    /// number after it.
    private mutating func readNumbers() -> String? {
        var output = ""
        var isSigned = false
        while source.skipSpaces() {
            let start = source.position
            if let sign = readSign() {
                guard !isSigned else { return nil }
                output += sign
                isSigned = true
                continue
            }
            guard output.isEmpty || isSigned, let number = readNumber() else {
                source.position = start
                break
            }
            output += number
            isSigned = false
        }
        return isSigned ? nil : output
    }

    /// `+-`, `+/-` or `\pm`, a plus or a minus.
    private mutating func readSign() -> String? {
        if ["+-", "+/-", "\\pm"].contains(where: { sign in source.skip(Array(sign)) }) { return "\\pm " }
        return ["+", "-"].first { sign in source.skip([Character(sign)]) }
    }

    /// `1.2`, `1,2`, `1.234(5)`, `1.2e3`, `1.2x10^3` or `10^{-3}`; nil when none of them is at `position`.
    private mutating func readNumber() -> String? {
        let whole = readDigits()
        var output = Self.groupingThousands(whole, fromTheRight: true)
        if let mark = character(at: 0), ".,".contains(mark), character(at: 1)?.isNumber == true {
            source.position += 1
            output += (mark == "," ? "\\mathord{,}" : ".") + Self.groupingThousands(readDigits(), fromTheRight: false)
        }
        // `e3` alone is a power of ten.
        guard !output.isEmpty else { return readPowerOfTen().map { power in "10^{" + power.exponent + "}" } }
        if character(at: 0) == "^" { return readExponent().map { exponent in output + "^{" + exponent + "}" } }
        if character(at: 0) == "(", character(at: 1)?.isNumber == true {
            source.position += 1
            let uncertainty = readDigits()
            guard source.skip([")"]) else { return nil }
            output += "(" + uncertainty + ")"
        }
        return output + (readPowerOfTen().map { power in power.sign + "10^{" + power.exponent + "}" } ?? "")
    }

    /// `e3`, `E3`, `*10^3`, `x10^3` or `\times 10^3`: the exponent, and the sign mhchem multiplies with there.
    private mutating func readPowerOfTen() -> (sign: String, exponent: String)? {
        let start = source.position
        if let letter = character(at: 0), "eE".contains(letter) {
            source.position += 1
            if let exponent = readInteger() { return (letter == "e" ? "\\cdot " : "\\times ", exponent) }
        } else if source.skipSpaces(), let sign = ["*", "x", "×", "\\times"].first(where: { sign in source.skip(Array(sign)) }), source.skipSpaces(),
                  source.skip(["1", "0"]), character(at: 0) == "^", let exponent = readExponent() {
            return (sign == "*" ? "\\cdot " : "\\times ", exponent)
        }
        source.position = start
        return nil
    }

    /// Three digits together, when there are more than four, counted from the decimal sign.
    private static func groupingThousands(_ digits: String, fromTheRight: Bool) -> String {
        guard digits.count > 4 else { return digits }
        let firstLength = fromTheRight ? digits.count % 3 : 0
        var output = ""
        for (offset, digit) in digits.enumerated() {
            if offset > 0, (offset - firstLength).isMultiple(of: 3) { output += "\\hspace{2mu}" }
            output.append(digit)
        }
        return output
    }

    // MARK: Units

    /// Everything to the end: groups of units with `/` between them, or two over one another for `//`.
    private mutating func readUnits() -> String? {
        var groups: [Group] = []
        var isFraction = false
        repeat {
            guard let group = readGroup() else { return nil }
            groups.append(group)
            guard source.skip(["/"]) else { break }
            let isDoubled = source.skip(["/"])
            guard groups.count == 1 || !isDoubled && !isFraction else { return nil }
            isFraction = isDoubled
        } while true
        if isFraction { return "\\tfrac{" + groups[0].latex + "}{" + groups[1].latex + "}" }
        var output = Group()
        for group in groups.reversed() {
            guard !output.latex.isEmpty else {
                output = group
                continue
            }
            let slash = group.isCompound || output.isCompound ? "\\,/\\," : "/"
            output = Group(latex: group.latex + slash + output.latex, isCompound: true)
        }
        return output.latex
    }

    /// Units side by side, `kg m2`, or with a dot between them, `N*m`; in parentheses too.
    private mutating func readGroup() -> Group? {
        guard source.skipSpaces() else { return nil }
        let isInParentheses = source.skip(["("])
        guard let firstUnit = readUnit() else { return nil }
        var group = Group(latex: firstUnit, isCompound: isInParentheses)
        while true {
            let unitEnd = source.position
            guard source.skipSpaces(), let next = character(at: 0), !"/)".contains(next) else { break }
            let isSpaced = source.position > unitEnd
            let hasDot = source.skip(["*"]) || source.skip(["."])
            guard source.skipSpaces(), let unit = readUnit() else { return nil }
            group.latex += (hasDot ? "\\hspace{1mu}\\mathord{\\cdot}\\hspace{1mu}" : isSpaced ? "\\hspace{3mu}" : "") + unit
            group.isCompound = group.isCompound || hasDot || isSpaced
        }
        guard isInParentheses else { return group }
        guard source.skip([")"]) else { return nil }
        _ = source.skipSpaces()
        return Group(latex: "(" + group.latex + ")", isCompound: true)
    }

    /// `kJ`, `\mu m`, `°C`, `\%`, with the power written after it, `s-2`, `s^{-2}` or `m2`.
    private mutating func readUnit() -> String? {
        var output = ""
        if ["°", "^o", "^{o}", "^\\circ", "^{\\circ}"].contains(where: { degree in source.skip(Array(degree)) }) { output = "{}^{\\circ}" }
        let hasDegree = !output.isEmpty
        guard let name = readUnitName() else { return nil }
        guard !name.isEmpty else { return hasDegree ? output : nil }
        output += "\\mathrm{" + name + "}"
        guard let next = character(at: 0), next == "^" || next.isNumber || "+-".contains(next) else { return output }
        return (next == "^" ? readExponent() : readInteger()).map { exponent in output + "^{" + exponent + "}" }
    }

    /// Letters and the signs units are written with; nil for another command.
    private mutating func readUnitName() -> String? {
        var name = ""
        while let next = character(at: 0) {
            if next.isLetter {
                name.append(next)
                source.position += 1
                continue
            }
            guard next == "\\" else { break }
            guard let command = source.readCommandName(), command == "%" || Self.commandsInUnits.contains(command) else { return nil }
            name += "\\" + command
            // The space, or the braces, end the command and are nothing of the unit.
            if command != "%", source.skip(["{", "}"]) || character(at: 0)?.isWhitespace == true { _ = source.skipSpaces() }
            if character(at: 0)?.isLetter == true { name.append(" ") }
        }
        return name
    }

    // MARK: Reading

    private func character(at distance: Int) -> Character? {
        let offset = source.position + distance
        return offset < source.characters.count ? source.characters[offset] : nil
    }

    private mutating func readDigits() -> String {
        var digits = ""
        while let digit = character(at: 0), digit.isASCII, digit.isNumber {
            digits.append(digit)
            source.position += 1
        }
        return digits
    }

    /// Digits with or without a sign; nil when there are none.
    private mutating func readInteger() -> String? {
        let sign = character(at: 0).flatMap { character in "+-".contains(character) ? character : nil }
        if sign != nil { source.position += 1 }
        let digits = readDigits()
        return digits.isEmpty ? nil : (sign.map { sign in String(sign) } ?? "") + digits
    }

    /// The integer after a `^`, in braces or not.
    private mutating func readExponent() -> String? {
        source.position += 1
        let isBraced = source.skip(["{"])
        guard let exponent = readInteger(), !isBraced || source.skip(["}"]) else { return nil }
        return exponent
    }
}
