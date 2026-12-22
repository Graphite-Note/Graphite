/**
 * File: CodeUnits.swift
 * ---------------------
 * Layer: Core
 * Description: The UTF-16 units code is read by: the signs the scanners test for, and whether a
 *              unit is a digit, a letter or a space.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// UTF-16 units the scanners of code test for.
enum CodeUnits {
    static let lineFeed = UInt16(UInt8(ascii: "\n"))
    static let carriageReturn = UInt16(UInt8(ascii: "\r"))
    static let space = UInt16(UInt8(ascii: " "))
    static let tab = UInt16(UInt8(ascii: "\t"))
    static let backslash = UInt16(UInt8(ascii: "\\"))
    static let underscore = UInt16(UInt8(ascii: "_"))
    static let dot = UInt16(UInt8(ascii: "."))
    static let colon = UInt16(UInt8(ascii: ":"))
    static let semicolon = UInt16(UInt8(ascii: ";"))
    static let comma = UInt16(UInt8(ascii: ","))
    static let hash = UInt16(UInt8(ascii: "#"))
    static let at = UInt16(UInt8(ascii: "@"))
    static let dollar = UInt16(UInt8(ascii: "$"))
    static let percent = UInt16(UInt8(ascii: "%"))
    static let backtick = UInt16(UInt8(ascii: "`"))
    static let tilde = UInt16(UInt8(ascii: "~"))
    static let singleQuote = UInt16(UInt8(ascii: "'"))
    static let doubleQuote = UInt16(UInt8(ascii: "\""))
    static let openingParenthesis = UInt16(UInt8(ascii: "("))
    static let closingParenthesis = UInt16(UInt8(ascii: ")"))
    static let openingBracket = UInt16(UInt8(ascii: "["))
    static let closingBracket = UInt16(UInt8(ascii: "]"))
    static let openingBrace = UInt16(UInt8(ascii: "{"))
    static let closingBrace = UInt16(UInt8(ascii: "}"))
    static let lessThan = UInt16(UInt8(ascii: "<"))
    static let greaterThan = UInt16(UInt8(ascii: ">"))
    static let equals = UInt16(UInt8(ascii: "="))
    static let exclamation = UInt16(UInt8(ascii: "!"))
    static let question = UInt16(UInt8(ascii: "?"))
    static let asterisk = UInt16(UInt8(ascii: "*"))
    static let ampersand = UInt16(UInt8(ascii: "&"))
    static let plus = UInt16(UInt8(ascii: "+"))
    static let minus = UInt16(UInt8(ascii: "-"))
    static let slash = UInt16(UInt8(ascii: "/"))

    static func isDigit(_ unit: UInt16) -> Bool { unit >= 48 && unit <= 57 }
    static func isHexadecimalDigit(_ unit: UInt16) -> Bool { isDigit(unit) || (unit >= 65 && unit <= 70) || (unit >= 97 && unit <= 102) }
    static func isASCIILetter(_ unit: UInt16) -> Bool { (unit >= 65 && unit <= 90) || (unit >= 97 && unit <= 122) }
    static func isUppercaseASCIILetter(_ unit: UInt16) -> Bool { unit >= 65 && unit <= 90 }
    static func isLowercaseASCIILetter(_ unit: UInt16) -> Bool { unit >= 97 && unit <= 122 }
    static func isSpace(_ unit: UInt16) -> Bool { unit == space || unit == tab || unit == 0x0C || unit == 0xA0 }
}
