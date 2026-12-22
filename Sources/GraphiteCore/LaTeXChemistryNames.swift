/**
 * File: LaTeXChemistryNames.swift
 * -------------------------------
 * Layer: Core
 * Description: The letters and the numbers of a `\ce{…}`: elements, words, Greek letters, variables and amounts.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

extension LaTeXChemistry {
    private static let smallGreekLetters: Set<String> = ["alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda", "mu",
                                                         "nu", "xi", "omicron", "pi", "rho", "sigma", "tau", "upsilon", "phi", "chi", "psi", "omega"]
    private static let capitalGreekLetters: Set<String> = ["Gamma", "Delta", "Theta", "Lambda", "Xi", "Pi", "Sigma", "Upsilon", "Phi", "Psi", "Omega"]
    /// Names that begin with a small letter which is no amount.
    private static let namesWithSmallFirstLetter = ["pOH", "pH", "pC", "pK", "iPr", "iBu"].map { name in Array(name) }

    static func isLetter(_ character: Character) -> Bool {
        character.isASCII && character.isLetter || isGreekLetter(character)
    }

    static func isSmallLatinLetter(_ character: Character) -> Bool { character.isASCII && character.isLowercase }

    static func isDigit(_ character: Character) -> Bool { character.isASCII && character.isNumber }

    private static func isGreekLetter(_ character: Character) -> Bool {
        "α"..."ω" ~= character || "Α"..."Ω" ~= character
    }

    /// Whether the next sign after `offset` that is no space is a capital letter, before which a small letter is an amount.
    private func isBeforeCapitalLetter(_ offset: Int) -> Bool {
        characters[offset...].first { character in !character.isWhitespace }.map { character in character.isASCII && character.isUppercase } == true
    }

    /// Letters as they stand, upright. A small letter before a capital one is a variable amount (`n H2O`), and before a hyphen
    /// it tells a compound from others (`n-Butane`): both are slanted. Other small letters are a word, or an electron.
    mutating func readElement() -> Bool {
        let nameStart = position
        guard let name = readName() else { return false }
        let letters = characters[nameStart..<position]
        let isAfterSpace = preceding == .nothing || preceding == .space
        if letters == ["v"], preceding == .space, isAtSpaceCommaOrEnd(position) { return writeGasOrPrecipitateArrow("\\downarrow ") }
        guard preceding != .mark, letters != ["v"] else { return false }
        lastElementIsOneSmallLetter = false
        if Self.namesWithSmallFirstLetter.contains(Array(letters)) {
            guard isAtSpaceCommaOrEnd(position) || isAt(position, where: ")]".contains) else { return false }
        } else if Self.isSmallLatinLetter(letters[nameStart]) {
            if isBeforeCapitalLetter(nameStart + 1) {
                position = nameStart + 1
                guard isAfterSpace else { return false }
                return writeAmount(String(letters.prefix(1)))
            }
            guard isAfterSpace || preceding == .bond || preceding == .amount, letters.allSatisfy(\.isLowercase) else { return false }
            lastElementIsOneSmallLetter = letters.count == 1
            if lastElementIsOneSmallLetter, isAt(position, where: { character in character == "/" }) { return isAfterSpace && readVariableFraction() }
            if lastElementIsOneSmallLetter, isAfterSpace, isAt(position, where: { character in character == "-" }), isNamePart(at: position + 1) {
                writeSpaceAndAmount()
                output += letters + Self.hyphen
                position += 1
                preceding = .nothing
                return true
            }
        }
        writeSpaceAndAmount()
        output += "\\mathrm{" + name + "}"
        preceding = .element
        return true
    }

    /// The letters at `position`, Greek ones by their commands too, as LaTeX; nil when another command is among them.
    private mutating func readName() -> String? {
        var name = ""
        var greekLetterCount = 0
        var letterCount = 0
        while position < characters.count {
            let character = characters[position]
            if Self.isLetter(character) {
                name.append(character)
                if Self.isGreekLetter(character), character.isLowercase { greekLetterCount += 1 }
                position += 1
            } else {
                guard character == "\\" else { break }
                let command = String(characters[(position + 1)...].prefix { letter in letter.isASCII && letter.isLetter })
                let isSmall = Self.smallGreekLetters.contains(command)
                guard isSmall || Self.capitalGreekLetters.contains(command) else { return nil }
                if isSmall { greekLetterCount += 1 }
                position += 1 + command.count
                name += "\\" + command
                // The space ends the command, and is none of the formula's.
                while isAt(position, where: \.isWhitespace) { position += 1 }
                if isAt(position, where: Self.isLetter) { name.append(" ") }
            }
            letterCount += 1
        }
        lastElementIsOneSmallGreekLetter = letterCount == 1 && greekLetterCount == 1
        return name
    }

    /// Whether a name goes on at `offset`, after a hyphen.
    func isNamePart(at offset: Int) -> Bool {
        isAt(offset) { character in Self.isLetter(character) || "\\([".contains(character) }
    }

    private mutating func writeAmount(_ amount: String) -> Bool {
        if hasPendingSpace { writeSpaceAndAmount() }
        output += amount
        hasPendingAmount = true
        preceding = .amount
        return true
    }

    /// `n/2`, whose letter was read.
    private mutating func readVariableFraction() -> Bool {
        let variable = String(characters[position - 1])
        position += 1
        let denominator = readDigits()
        guard !denominator.isEmpty, !isAt(position, where: { character in !character.isWhitespace && !character.isUppercase && !"([".contains(character) })
        else { return false }
        return writeAmount("\\tfrac{" + variable + "}{" + denominator + "}")
    }

    /// A count after an element, or an amount before a formula: `2`, `0.5`, `0,5`, `1/2` or `2n`.
    mutating func readNumber() -> Bool {
        if preceding == .element || preceding == .oxidationNumber {
            output += Self.scriptBase + "_{" + readDigits() + "}"
            preceding = .count
            return true
        }
        guard preceding == .nothing || preceding == .space else { return false }
        let wholeNumber = readDigits()
        var number = wholeNumber
        var amount = wholeNumber
        if isAt(position, where: "./,".contains), isAt(position + 1, where: Self.isDigit) {
            let separator = characters[position]
            position += 1
            let secondNumber = readDigits()
            number += String(separator) + secondNumber
            amount = separator == "/" ? "\\tfrac{" + wholeNumber + "}{" + secondNumber + "}"
                : wholeNumber + (separator == "," ? "\\mathord{,}" : ".") + secondNumber
        }
        if !number.contains("/"), readNumberOfName(number) { return true }
        guard !isAt(position, where: "^_-+/.,;".contains) else { return false }
        if isAt(position, where: Self.isSmallLatinLetter), isBeforeCapitalLetter(position + 1) {
            amount.append(characters[position])
            position += 1
        }
        return writeAmount(amount)
    }

    /// The places of a compound's groups, `1,2-Dichloroethane`, or an orbital, `3d^{10}`, whose `number` was read; false for another
    /// number.
    private mutating func readNumberOfName(_ number: String) -> Bool {
        let letters = characters[position...].prefix { character in Self.isLetter(character) || character == "\\" }
        if isAt(position, where: { character in character == "-" }), isNamePart(at: position + 1) {
            writeSpaceAndAmount()
            output += number + Self.hyphen
            position += 1
            preceding = .nothing
            return true
        }
        let isOrbital = number.count < 3 && ["s", "p", "d", "f", "g", "h", "sp"].contains(String(letters))
        guard isOrbital || isAt(position, where: { character in character == "," }) else { return false }
        writeSpaceAndAmount()
        output += number + (isOrbital ? "\\mathrm{" + String(letters) + "}" : "")
        position = letters.endIndex
        preceding = .element
        lastElementIsOneSmallLetter = letters.count == 1
        lastElementIsOneSmallGreekLetter = false
        return true
    }

    mutating func readDigits() -> String {
        let start = position
        while isAt(position, where: Self.isDigit) { position += 1 }
        return String(characters[start..<position])
    }
}
