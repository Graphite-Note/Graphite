/**
 * File: PastedFormulaAndCode.swift
 * --------------------------------
 * Layer: Core
 * Description: What a web page says about a formula and a code block, for pasting them as Markdown.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

/// A `math` element being read from pasted HTML. KaTeX, ChatGPT and Wikipedia write the formula's LaTeX in it as an annotation,
/// beside the symbols as they are shown.
struct PastedFormula {
    let isDisplayed: Bool
    /// The LaTeX as the page has it, character references included.
    private(set) var source = ""
    /// The text of the symbols, for a page that gives no LaTeX.
    private(set) var shownText = ""
    private var annotationEncoding: String?

    init(isDisplayed: Bool) {
        self.isDisplayed = isDisplayed
    }

    mutating func handleTag(named name: String, isClosing: Bool, attributes: [String: String]) {
        guard name == "annotation" else { return }
        annotationEncoding = isClosing ? nil : attributes["encoding"]?.lowercased() ?? ""
    }

    mutating func append(_ text: String) {
        switch annotationEncoding {
        case nil: shownText += text
        case let encoding? where encoding.hasSuffix("tex"): source += text
        case _?: break
        }
    }
}

/// The language of a code block as web pages name it: a class such as `language-python`, `lang-js` or GitHub's
/// `highlight-source-shell`.
enum PastedCodeLanguage {
    private static let classPrefixes = ["language-", "lang-", "highlight-source-"]

    /// The language to write after a fence, or an empty text when the classes name none.
    static func name(inClasses classes: String?) -> String {
        guard let classes else { return "" }
        for className in classes.split(whereSeparator: \.isWhitespace) {
            for prefix in classPrefixes where className.hasPrefix(prefix) {
                let name = className.dropFirst(prefix.count)
                let isLanguageName = name.allSatisfy { character in
                    character.isASCII && (character.isLetter || character.isNumber || "+#-_.".contains(character))
                }
                if !name.isEmpty, isLanguageName, name != "none" { return String(name) }
            }
        }
        return ""
    }
}
