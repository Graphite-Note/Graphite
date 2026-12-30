import Foundation

/// Inline math, `$…$` within one line, as Obsidian reads it. The editor's styling, the
/// reading view's math protection and text colors all find formulas here; the reading view
/// writes this pattern into its one pass for `$$…$$` and `$…$`
/// (`ReadingMathPreparationPattern.mathSpanPattern`), and `InlineMathRuleTests` holds the two
/// to the same text.
///
/// The opening `$` is not preceded by `\` or `$` and not followed by whitespace or `$`; the
/// closing `$` is not preceded by whitespace and not followed by a digit, so "$5 and $10"
/// are prices, nor by `$`, which would start display math. Between them a backslash escapes
/// the next character, so `$a\$b$` is one formula holding a dollar sign, as MathJax reads
/// `\$`, and `\$` never closes one.
///
/// This keeps the editor's rule. The reading view and text colors allowed no `$` inside a
/// formula and no backslash before the closing `$`, so `$a\$b$` was a formula for the
/// editor and text for them, and `$a\\$` (a formula ending in an escaped backslash) was
/// text for them. The editor's rule is the one Obsidian and MathJax follow for escapes.
enum MarkdownInlineMathSyntax {
    /// A formula: its range, both `$` included, and the range of its LaTeX between them.
    struct Formula: Equatable {
        let range: NSRange
        let latexRange: NSRange
    }

    private static let pattern = MarkdownInlineMathPattern.formula.compiled()
    private static let linkPattern = MarkdownInlineMathPattern.link.compiled()

    /// The formulas in `range` of `text`, left to right. A formula never crosses a line break.
    static func formulas(in text: String, range: NSRange) -> [Formula] {
        matches(of: pattern, in: text, range: range).map { match in Formula(range: match.range, latexRange: match.range(at: 1)) }
    }

    /// What a pattern for formulas finds in `range` of `text`, left to right, beside the text's links: of a formula and a
    /// link that share characters the one that starts first is read, as in Obsidian. A `$` in a `[[link]]` or in an
    /// address is text, so `[[US$]] and [[A$]]` are two links, and a formula in a link's text ends in it.
    static func matches(of formulaPattern: NSRegularExpression, in text: String, range: NSRange) -> [NSTextCheckingResult] {
        let found = formulaPattern.matches(in: text, range: range)
        guard !found.isEmpty, text.utf8.contains(UInt8(ascii: "[")) else { return found }
        var units = [unichar](repeating: 0, count: range.length)
        (text as NSString).getCharacters(&units, range: range)
        var matches: [NSTextCheckingResult] = []
        var foundIndex = 0
        var openings = LinkOpenings()
        var lineStart = 0
        var firstOfLine = 0
        var hasFormulaInLink = false
        // Neither a link nor a formula crosses a line break, and most formulas stand outside links: only the lines where
        // one starts in what may be a link are read by both patterns.
        func endLine(at lineEnd: Int) {
            if hasFormulaInLink {
                matches += matchesBesideLinks(of: formulaPattern, in: text, line: NSRange(location: range.location + lineStart, length: lineEnd - lineStart))
            } else {
                matches += found[firstOfLine..<foundIndex]
            }
        }
        for index in units.indices {
            if foundIndex < found.count, found[foundIndex].range.location == range.location + index {
                foundIndex += 1
                if openings.mayBeInLink { hasFormulaInLink = true }
            }
            guard units[index] == LinkOpenings.lineFeed else {
                openings.read(units[index])
                continue
            }
            endLine(at: index)
            if foundIndex == found.count { return matches }
            openings = LinkOpenings()
            lineStart = index + 1
            firstOfLine = foundIndex
            hasFormulaInLink = false
        }
        endLine(at: units.count)
        return matches
    }

    /// Whether a place on a line may be in a link, told from the brackets and parentheses before it: never no where
    /// `linkPattern` finds one, at times yes where it does not.
    private struct LinkOpenings {
        static let lineFeed = unichar(UInt8(ascii: "\n"))
        private static let backslash = unichar(UInt8(ascii: "\\"))
        private static let openingBracket = unichar(UInt8(ascii: "[")), closingBracket = unichar(UInt8(ascii: "]"))
        private static let openingParenthesis = unichar(UInt8(ascii: "(")), closingParenthesis = unichar(UInt8(ascii: ")"))

        private var bracketDepth = 0
        /// The open parentheses since a `](`; 0 outside an address.
        private var addressDepth = 0
        private var isEscaped = false
        private var followsClosingBracket = false

        var mayBeInLink: Bool { bracketDepth > 0 || addressDepth > 0 }

        mutating func read(_ unit: unichar) {
            // A backslash escapes a bracket in a link's text, and nothing in an address.
            if unit == Self.openingParenthesis, addressDepth > 0 || followsClosingBracket { addressDepth += 1 }
            if unit == Self.closingParenthesis, addressDepth > 0 { addressDepth -= 1 }
            followsClosingBracket = unit == Self.closingBracket
            guard !isEscaped else { isEscaped = false; return }
            if unit == Self.openingBracket { bracketDepth += 1 }
            if unit == Self.closingBracket, bracketDepth > 0 { bracketDepth -= 1 }
            isEscaped = unit == Self.backslash
        }
    }

    /// `matches(of:in:range:)` for one line, where a link and a formula share characters.
    private static func matchesBesideLinks(of formulaPattern: NSRegularExpression, in text: String,
                                           line range: NSRange) -> [NSTextCheckingResult] {
        var matches: [NSTextCheckingResult] = []
        var location = range.location
        // The characters before `location` still say whether a `$` or a bracket there is escaped.
        func first(_ pattern: NSRegularExpression, from start: Int? = nil) -> NSTextCheckingResult? {
            let start = start ?? location
            return pattern.firstMatch(in: text, options: .withTransparentBounds, range: NSRange(location: start, length: NSMaxRange(range) - start))
        }
        // Brackets that open in code, as in "type `[[` for", open no link.
        let codeRanges = SortedRangeSet(MarkdownCodeRanges.codeSpans(in: text as NSString, range: range).map(\.range))
        func firstLink() -> NSTextCheckingResult? {
            var link = first(linkPattern)
            while let found = link, codeRanges.intersects(NSRange(location: found.range.location, length: 1)) {
                link = first(linkPattern, from: found.range.location + 1)
            }
            return link
        }
        var nextLink = firstLink()
        var nextFormula = first(formulaPattern)
        // Each is looked for again only once it was passed, so a long line of links is not read once per link.
        while let formula = nextFormula {
            if formula.range.location < location { nextFormula = first(formulaPattern); continue }
            if let link = nextLink, link.range.location < location { nextLink = firstLink() }
            guard let link = nextLink, link.range.location < formula.range.location else {
                matches.append(formula)
                location = NSMaxRange(formula.range)
                continue
            }
            let linkTextRange = link.range(at: 1)
            if linkTextRange.location != NSNotFound {
                matches += formulaPattern.matches(in: text, range: linkTextRange)
            }
            location = NSMaxRange(link.range)
        }
        return matches
    }

    /// The parts of `text` that are a link's target and not shown text: a whole `[[link]]`, a picture, and the address after a link's text.
    static func linkTargetRanges(in text: String, range: NSRange) -> [NSRange] {
        guard text.utf8.contains(UInt8(ascii: "[")) else { return [] }
        return linkPattern.matches(in: text, range: range).map { match in
            let linkTextRange = match.range(at: 1)
            guard linkTextRange.location != NSNotFound else { return match.range }
            return NSRange(location: NSMaxRange(linkTextRange), length: NSMaxRange(match.range) - NSMaxRange(linkTextRange))
        }
    }
}

/// The constant patterns of `MarkdownInlineMathSyntax`; `StaticPatternTests` compiles every case.
/// A formula's LaTeX cannot hold an unescaped `$`, so it always ends at the first one, and
/// the possessive quantifiers say so: the pattern never backtracks into the LaTeX, which
/// keeps it as fast as the simpler patterns it replaced.
enum MarkdownInlineMathPattern: String, StaticPatternSet {
    case formula = #"(?<![\\$])\$(?![\s$])((?:[^$\r\n\\]++|\\.)++)(?<!\s)\$(?![$\d])"#
    /// A `[[link]]`, a picture `![text](address)`, or a link `[text](address)` with its text, whose brackets pair up.
    /// A wikilink holds no `[[`, so the `[[` of "Type `[[` for …, as in [[Plan]]" opens none that reaches to "]]".
    case link = #"(?<!\\)(?:\[\[(?:(?!\[\[)[^\]\n])++\]\]|!\[[^\[\]\n]*\]\((?:[^()\n]|\([^()\n]*\))*\)|\[((?:[^\[\]\\\n]|\\.|\[[^\[\]\n]*\])*)\]\((?:[^()\n]|\([^()\n]*\))*\))"#
}
