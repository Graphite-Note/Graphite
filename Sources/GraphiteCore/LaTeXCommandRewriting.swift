/**
 * File: LaTeXCommandRewriting.swift
 * ---------------------------------
 * Layer: Core
 * Description: One walk over a formula that rewrites what the typesetter reads otherwise than
 *              MathJax: declarations that last to the end of a group, and commands it knows
 *              under another name.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation

/// MathJax's `\color{…}` and the font declarations change the remainder of their group, and a
/// cell of an environment or a `\left…\right` pair is a group; the native typesetter instead
/// consumes just one following atom. The walk converts declarations to explicit groups, closing
/// them where the group ends: before the enclosing brace, `\end` or `\right`, or at the `&` or
/// `\\` that ends the cell. Nested declarations override their parent color without leaking out
/// of their group.
struct LaTeXCommandRewriting {
    /// Three low dots as TeX sets `\ldots`, 3 mu apart; the math font's `…` has them closer.
    private static let lowDots = "{.\\,.\\,.}"

    /// Commands the typesetter knows under another name, or that it draws no differently:
    /// each is replaced by this text. Sizes (`\small`) and `\smash` draw nothing of their own here.
    private static let commandAliases: [String: String] = [
        "lvert": "\\vert", "rvert": "\\vert", "lVert": "\\Vert", "rVert": "\\Vert",
        "lbrack": "[", "rbrack": "]", "textbar": "|", "textless": "<", "textgreater": ">",
        "mathscr": "\\mathcal", "textnormal": "\\textrm", "mbox": "\\text", "hbox": "\\text",
        "dag": "\\dagger", "ddag": "\\ddagger", "textdegree": "\\degree", "textmu": "\\mu",
        "ldots": lowDots, "dotsc": lowDots, "dotso": lowDots, "dotsb": "\\cdots", "dotsm": "\\cdots", "dotsi": "\\cdots",
        "thinspace": "\\,", "medspace": "\\>", "thickspace": "\\;", "negthinspace": "\\!", "enspace": "\\>\\;",
        "shortparallel": "\\parallel", "shortmid": "\\mid",
        "bmod": "\\mathbin{\\mathrm{mod}}", "sp": "^", "sb": "_",
        "varGamma": "\\mathit{\\Gamma}", "varDelta": "\\mathit{\\Delta}", "varTheta": "\\mathit{\\Theta}",
        "varLambda": "\\mathit{\\Lambda}", "varXi": "\\mathit{\\Xi}", "varPi": "\\mathit{\\Pi}",
        "varSigma": "\\mathit{\\Sigma}", "varUpsilon": "\\mathit{\\Upsilon}", "varPhi": "\\mathit{\\Phi}",
        "varPsi": "\\mathit{\\Psi}", "varOmega": "\\mathit{\\Omega}",
        "tiny": "", "scriptsize": "", "footnotesize": "", "small": "", "normalsize": "", "large": "",
        "Large": "", "LARGE": "", "huge": "", "Huge": "", "smash": "", "allowbreak": "",
        "lt": "<", "gt": ">", "Box": "\\square", "smallsetminus": "\\setminus", "complement": "\u{2201}", "eth": "\u{F0}",
        "digamma": "\u{3DD}", "pounds": "\u{A3}", "mathstrut": "\\vphantom{(}", "strut": "\\vphantom{(}", "mspace": "\\hspace",
        "textup": "\\textrm", "ldotp": "\\mathpunct{.}", "mathinner": "\\mathord", "displaylimits": "", "idotsint": "\\int\\cdots\\int",
        "varlimsup": "\\mathop{\\overline{\\lim}}", "varliminf": "\\mathop{\\underline{\\lim}}",
        "varinjlim": "\\mathop{\\underrightarrow{\\lim}}", "varprojlim": "\\mathop{\\underleftarrow{\\lim}}",
    ]

    /// Commands whose braced argument is text, in which `$…$` is math.
    static let textCommands: Set<String> = ["text", "textrm", "textbf", "textit", "textsf", "texttt", "textnormal", "mbox", "hbox"]

    /// Spaces of a length written without braces (`\mkern-3mu`), which the typesetter reads in `\hspace{…}`.
    private static let unbracedSpaceCommands: Set<String> = ["kern", "mkern", "hskip", "mskip"]

    /// The bra-ket notation: what is drawn before and after the argument.
    private static let braKetDelimiters: [String: (opening: String, closing: String)] = [
        "bra": ("\\langle ", "\\vert "), "ket": ("\\vert ", "\\rangle "), "braket": ("\\langle ", "\\rangle "),
        "Bra": ("\\left\\langle ", "\\right\\vert "), "Ket": ("\\left\\vert ", "\\right\\rangle "),
    ]

    /// What `\not` before a relation is drawn as, where the typesetter does not know the pair itself.
    private static let negatedCharacters: [Character: String] = ["=": "\\neq", "<": "\\mathrel{\u{226E}}", ">": "\\mathrel{\u{226F}}", "|": "\\nmid"]
    private static let negatedCommands: [String: String] = [
        "le": "\\not\\leq", "ge": "\\not\\geq", "lt": "\\mathrel{\u{226E}}", "gt": "\\mathrel{\u{226F}}", "exists": "\\nexists", "ni": "\\mathrel{\u{220C}}",
        "to": "\\nrightarrow", "rightarrow": "\\nrightarrow", "leftarrow": "\\nleftarrow",
        "Rightarrow": "\\nRightarrow", "Leftarrow": "\\nLeftarrow", "Leftrightarrow": "\\nLeftrightarrow",
    ]

    /// Font declarations, which last to the end of their group; the typesetter's commands
    /// for these fonts take one argument.
    private static let fontDeclarations: [String: String] = [
        "rm": "\\mathrm", "bf": "\\mathbf", "it": "\\mathit", "sf": "\\mathsf", "tt": "\\mathtt", "cal": "\\mathcal",
    ]

    /// amsmath's `\dots` is centered before these, binary operators and relations, and low
    /// otherwise.
    private static let commandsAfterCenteredDots: Set<String> = [
        "cdot", "times", "pm", "mp", "ast", "circ", "bullet", "oplus", "otimes", "cup", "cap", "wedge", "vee", "land", "lor",
        "leq", "le", "geq", "ge", "neq", "ne", "equiv", "approx", "sim", "simeq", "cong", "to", "rightarrow", "leftarrow",
        "Rightarrow", "Leftarrow", "implies", "iff", "subset", "subseteq", "supset", "supseteq", "in",
    ]
    private static let charactersAfterCenteredDots: Set<Character> = ["+", "-", "=", "<", ">"]

    /// How far one level of a formula reaches, for a declaration that lasts to the end of it.
    private struct DeclarationScope {
        /// Braces the walk opened for declarations at this level, to close at its end.
        var openDeclarations = 0
        /// Written after the brace that ends this level.
        var textAfterBrace = ""
        /// A cell of an environment, which `&` and `\\` end, as they end a TeX group.
        var isEnvironment = false
    }

    private let characters: [Character]
    private var output = ""
    private var scopes = [DeclarationScope()]
    private var position = 0

    private init(_ latex: String) {
        characters = Array(latex)
    }

    /// `latex` as the typesetter can read it.
    static func rewriting(_ latex: String) -> String {
        var rewriting = LaTeXCommandRewriting(latex)
        rewriting.walk()
        return rewriting.output
    }

    private mutating func walk() {
        while position < characters.count {
            let character = characters[position]
            if character == "\\", position + 1 < characters.count {
                rewriteCommand()
                continue
            }
            if character == "{" {
                if LaTeXArgumentReader.isDecimalComma(in: characters, at: position) {
                    output += "\\mathord{,}"
                    position += 3
                    continue
                }
                scopes.append(DeclarationScope())
            } else if character == "}" {
                let textAfterBrace = scopes[scopes.count - 1].textAfterBrace
                leaveScope()
                output += "}" + textAfterBrace
                position += 1
                continue
            } else if character == "&", scopes[scopes.count - 1].isEnvironment {
                closeScopeDeclarations()
            }
            output.append(character)
            position += 1
        }
        // Leave malformed, unclosed source groups for the typesetter to reject.
        if scopes.count == 1 {
            closeScopeDeclarations()
        }
    }

    /// Ends the innermost scope; the outermost one lasts to the end of the formula.
    private mutating func leaveScope() {
        guard scopes.count > 1 else { return }
        closeScopeDeclarations()
        scopes.removeLast()
    }

    private mutating func closeScopeDeclarations() {
        output += String(repeating: "}", count: scopes[scopes.count - 1].openDeclarations)
        scopes[scopes.count - 1].openDeclarations = 0
    }

    /// Rewrites the command at `position`, a backslash with something after it.
    private mutating func rewriteCommand() {
        let commandStart = position
        position += 1
        while position < characters.count, characters[position].isASCII, characters[position].isLetter {
            position += 1
        }
        if position == commandStart + 1 {
            rewriteEscapedSymbol(startingAt: commandStart)
            return
        }
        let command = String(characters[(commandStart + 1)..<position])
        var argumentStart = position
        while argumentStart < characters.count, characters[argumentStart].isWhitespace { argumentStart += 1 }
        let hasBracedArgument = argumentStart < characters.count && characters[argumentStart] == "{"

        if rewriteWithArgument(command: command, argumentStart: argumentStart, hasBracedArgument: hasBracedArgument) {
            return
        } else if command == "begin", hasBracedArgument, let nameEnd = characters[(argumentStart + 1)...].firstIndex(of: "}") {
            output += String(characters[commandStart...nameEnd])
            position = nameEnd + 1
            scopes.append(DeclarationScope(isEnvironment: true))
        } else if command == "end" || command == "right" {
            leaveScope()
            output += String(characters[commandStart..<position])
        } else if command == "left" {
            output += String(characters[commandStart..<position])
            scopes.append(DeclarationScope())
        } else if let font = Self.fontDeclarations[command] {
            output += font + "{"
            scopes[scopes.count - 1].openDeclarations += 1
        } else if command == "dots" {
            output += isBinaryOrRelation(at: argumentStart) ? "\\cdots" : Self.lowDots
        } else if let alias = Self.commandAliases[command] {
            output += alias
        } else {
            output += String(characters[commandStart..<position])
        }
    }

    /// The commands rewritten together with their argument, or with its opening brace. False when `command` is none of
    /// them, or its argument is not of the form that is rewritten.
    private mutating func rewriteWithArgument(command: String, argumentStart: Int, hasBracedArgument: Bool) -> Bool {
        if command == "not" { return rewriteNegation(argumentStart: argumentStart) }
        if Self.unbracedSpaceCommands.contains(command) { return rewriteSpace(lengthStart: argumentStart) }
        guard hasBracedArgument else { return rewriteWithOptionalArgument(command: command, argumentStart: argumentStart) }
        if command == "color" { return openColorDeclaration(argumentStart: argumentStart) }
        if command == "ce" { return rewriteWholeArgument(at: argumentStart, by: LaTeXChemistry.latex(for:)) }
        if command == "pu" { return rewriteWholeArgument(at: argumentStart, by: LaTeXPhysicalUnits.latex(for:)) }
        if command == "href" { return copyLinkAddress(argumentStart: argumentStart) }
        if Self.textCommands.contains(command) { return rewriteTextWithMath(command: command, argumentStart: argumentStart) }
        guard let delimiters = Self.braKetDelimiters[command] else { return false }
        output += "{" + delimiters.opening + "{"
        position = argumentStart + 1
        scopes.append(DeclarationScope(textAfterBrace: delimiters.closing + "}"))
        return true
    }

    /// The commands whose argument in brackets the typesetter does not read. `\smash[b]` keeps the size of what follows,
    /// as `\smash` does here; a color given in a model is written as the hex color it is.
    private mutating func rewriteWithOptionalArgument(command: String, argumentStart: Int) -> Bool {
        guard ["smash", "color", "textcolor"].contains(command), argumentStart < characters.count, characters[argumentStart] == "[",
              let optionEnd = characters[argumentStart...].firstIndex(of: "]") else { return false }
        let option = String(characters[(argumentStart + 1)..<optionEnd]).trimmingCharacters(in: .whitespaces)
        if command == "smash" {
            guard ["", "b", "t", "tb", "bt"].contains(option) else { return false }
            position = optionEnd + 1
            return true
        }
        guard let valueStart = characters[(optionEnd + 1)...].firstIndex(where: { character in !character.isWhitespace }), characters[valueStart] == "{",
              let valueEnd = LaTeXArgumentReader.groupEnd(in: characters, from: valueStart),
              let color = Self.colorArgument(model: option, value: String(characters[(valueStart + 1)..<(valueEnd - 1)])) else { return false }
        output += "\\textcolor{" + color + "}"
        if command == "color" {
            output += "{"
            scopes[scopes.count - 1].openDeclarations += 1
        }
        position = valueEnd
        return true
    }

    /// `1,0,0` in the model `rgb`, `255,0,0` in `RGB` and `0.5` in `gray` as a hex color, rounded down as MathJax does;
    /// nil for a value out of range and for the models MathJax does not know.
    static func colorArgument(model: String, value: String) -> String? {
        if model == "named" { return value }
        let numbers = value.split(separator: ",", omittingEmptySubsequences: false).map { number in Double(number.trimmingCharacters(in: .whitespaces)) }
        let largestNumber: Double = model == "RGB" ? 255 : 1
        let scale = 255 / largestNumber
        guard ["rgb": 3, "RGB": 3, "gray": 1][model] == numbers.count else { return nil }
        let components = numbers.compactMap { number in
            number.flatMap { number in (0...largestNumber).contains(number) ? Int(number * scale) : nil }
        }
        guard components.count == numbers.count else { return nil }
        return "#" + (model == "gray" ? Array(repeating: components[0], count: 3) : components).map { component in String(format: "%02x", component) }.joined()
    }

    /// Puts what `rewriting` makes of the argument in its place, as it is; false when it makes nothing of it.
    private mutating func rewriteWholeArgument(at argumentStart: Int, by rewriting: (ArraySlice<Character>) -> String?) -> Bool {
        guard let argumentEnd = LaTeXArgumentReader.groupEnd(in: characters, from: argumentStart),
              let latex = rewriting(characters[(argumentStart + 1)..<(argumentEnd - 1)]) else { return false }
        output += latex
        position = argumentEnd
        return true
    }

    /// Keeps the address of `\href{address}{text}` as it is, whatever commands its letters look like, without the backslashes
    /// that hide a sign from TeX: `\%20` is `%20` in the address. The text after it is rewritten as any other group.
    private mutating func copyLinkAddress(argumentStart: Int) -> Bool {
        guard let addressEnd = LaTeXArgumentReader.groupEnd(in: characters, from: argumentStart),
              let textStart = characters[addressEnd...].firstIndex(where: { character in !character.isWhitespace }),
              characters[textStart] == "{" else { return false }
        var writtenAddress = characters[(argumentStart + 1)..<(addressEnd - 1)]
        var address = ""
        while let character = writtenAddress.popFirst() {
            if character == "\\", let next = writtenAddress.first, "%#&_~$".contains(next) { continue }
            address.append(character)
        }
        if Self.isLinkAddress(address) { output += "\\href{" + address + "}" }
        position = textStart
        return true
    }

    /// Whether `address` is that of a web page or a file. As in Obsidian, others make no link: their text is drawn as any text is.
    private static func isLinkAddress(_ address: String) -> Bool {
        guard let scheme = URL(string: address.trimmingCharacters(in: .whitespaces))?.scheme?.lowercased() else { return false }
        return ["http", "https", "file"].contains(scheme)
    }

    /// A backslash and a character that is not a letter. Escaped braces and row breaks are not
    /// group boundaries, but a row break ends a cell. The typesetter knows `\:` as `\>`.
    private mutating func rewriteEscapedSymbol(startingAt commandStart: Int) {
        let symbol = characters[position]
        if symbol == "\\", scopes[scopes.count - 1].isEnvironment { closeScopeDeclarations() }
        output += symbol == ":" ? "\\>" : String(characters[commandStart...position])
        position += 1
    }

    /// `\color{…}` as an explicit group, when the argument at `argumentStart` is a plain name.
    private mutating func openColorDeclaration(argumentStart: Int) -> Bool {
        guard let argumentEnd = characters[(argumentStart + 1)...].firstIndex(of: "}"),
              !characters[(argumentStart + 1)..<argumentEnd].contains("{") else { return false }
        output += "\\textcolor" + String(characters[argumentStart...argumentEnd]) + "{"
        scopes[scopes.count - 1].openDeclarations += 1
        position = argumentEnd + 1
        return true
    }

    /// Text with math in it, `\text{if $x > 0$}`, as text and math one after the other, which is how the typesetter
    /// can draw it. False when the text at `argumentStart` has no math, or none that ends in it.
    private mutating func rewriteTextWithMath(command: String, argumentStart: Int) -> Bool {
        var segments: [String] = [""]
        var depth = 0
        var offset = argumentStart
        repeat {
            guard offset < characters.count else { return false }
            let character = characters[offset]
            if character == "$" {
                segments.append("")
            } else if character == "\\", offset + 1 < characters.count {
                segments[segments.count - 1] += String(characters[offset...(offset + 1)])
                offset += 1
            } else {
                if character == "{" { depth += 1 } else if character == "}" { depth -= 1 }
                segments[segments.count - 1].append(character)
            }
            offset += 1
        } while depth > 0
        guard segments.count > 1, !segments.count.isMultiple(of: 2) else { return false }
        // Without the braces around the whole text.
        segments[0].removeFirst()
        segments[segments.count - 1].removeLast()
        guard segments.allSatisfy(Self.hasBalancedBraces) else { return false }
        output += "{"
        for (segmentIndex, segment) in segments.enumerated() where !segment.isEmpty {
            // No segment holds a `$`, so none is taken apart again.
            output += segmentIndex.isMultiple(of: 2) ? Self.rewriting("\\" + command + "{" + segment + "}") : "{" + Self.rewriting(segment) + "}"
        }
        output += "}"
        position = offset
        return true
    }

    private static func hasBalancedBraces(_ text: String) -> Bool {
        var depth = 0
        var isEscaped = false
        for character in text {
            if !isEscaped, character == "{" { depth += 1 }
            if !isEscaped, character == "}" { depth -= 1 }
            guard depth >= 0 else { return false }
            isEscaped = character == "\\" && !isEscaped
        }
        return depth == 0
    }

    /// `\not` with the relation at `argumentStart`, when the typesetter does not know the two together.
    private mutating func rewriteNegation(argumentStart: Int) -> Bool {
        guard argumentStart < characters.count else { return false }
        if let negated = Self.negatedCharacters[characters[argumentStart]] {
            output += negated
            position = argumentStart + 1
            // What follows was not part of a command's name.
            if position < characters.count, characters[position].isLetter { output += " " }
            return true
        }
        guard characters[argumentStart] == "\\" else { return false }
        var nameEnd = argumentStart + 1
        while nameEnd < characters.count, characters[nameEnd].isASCII, characters[nameEnd].isLetter { nameEnd += 1 }
        guard let negated = Self.negatedCommands[String(characters[(argumentStart + 1)..<nameEnd])] else { return false }
        output += negated
        position = nameEnd
        return true
    }

    /// A length such as `-3mu` at `lengthStart`, as the argument of `\hspace`.
    private mutating func rewriteSpace(lengthStart: Int) -> Bool {
        var offset = lengthStart
        if offset < characters.count, "+-".contains(characters[offset]) { offset += 1 }
        let numberStart = offset
        while offset < characters.count, characters[offset].isASCII, characters[offset].isNumber || characters[offset] == "." { offset += 1 }
        let number = String(characters[lengthStart..<offset])
        guard offset > numberStart else { return false }
        while offset < characters.count, characters[offset] == " " { offset += 1 }
        guard offset + 2 <= characters.count, characters[offset].isLetter, characters[offset + 1].isLetter else { return false }
        output += "\\hspace{" + number + String(characters[offset..<(offset + 2)]) + "}"
        position = offset + 2
        return true
    }

    /// Whether a binary operator or a relation starts at `offset`, as far as `\dots` looks.
    private func isBinaryOrRelation(at offset: Int) -> Bool {
        guard offset < characters.count else { return false }
        guard characters[offset] == "\\" else { return Self.charactersAfterCenteredDots.contains(characters[offset]) }
        var nameEnd = offset + 1
        while nameEnd < characters.count, characters[nameEnd].isASCII, characters[nameEnd].isLetter { nameEnd += 1 }
        return Self.commandsAfterCenteredDots.contains(String(characters[(offset + 1)..<nameEnd]))
    }
}
