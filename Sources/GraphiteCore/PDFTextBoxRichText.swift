import Foundation

/// The rich text of a `/FreeText` annotation, its `/RC` entry: XHTML in the subset the PDF
/// standard takes from XFA, as Acrobat writes it. Each line of the box is one `<p>`, each
/// run of one look a `<span>` whose `style` gives all of it.
///
/// Links are not part of that subset; they are kept in Graphite's record of the box and
/// written as `/Link` annotations over the text.
public enum PDFTextBoxRichText {
    /// Bounds what is read from a file: the text, the depth of its elements and its runs.
    public static let maximumUTF16Count = 2_000_000
    public static let maximumNesting = 32

    // MARK: Writing

    public static func richText(of box: PDFTextBox) -> String {
        let bodyStyle = PDFTextStyleDeclarations.styleText(of: box.leadingAttributes) + ";text-align:"
            + PDFTextStyleDeclarations.cssAlignment(box.style.alignment)
        var text = "<?xml version=\"1.0\"?><body xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:xfa=\"http://www.xfa.org/schema/xfa-data/1.0/\""
            + " xfa:APIVersion=\"Acrobat:11.0.0\" xfa:spec=\"2.0.2\" style=\"" + escaped(bodyStyle) + "\">"
        for line in lines(of: box.runs) {
            text += "<p dir=\"ltr\">"
            for run in line {
                text += "<span style=\"" + escaped(PDFTextStyleDeclarations.styleText(of: run.attributes)) + "\">" + escaped(run.text) + "</span>"
            }
            text += "</p>"
        }
        return text + "</body>"
    }

    /// The runs of each line, without the line breaks; an empty line has no runs.
    static func lines(of runs: [PDFTextRun]) -> [[PDFTextRun]] {
        var lines: [[PDFTextRun]] = [[]]
        for run in runs {
            let pieces = run.text.split(separator: "\n", omittingEmptySubsequences: false)
            for (pieceIndex, piece) in pieces.enumerated() {
                if pieceIndex > 0 { lines.append([]) }
                if !piece.isEmpty { lines[lines.count - 1].append(PDFTextRun(text: String(piece), attributes: run.attributes)) }
            }
        }
        return lines
    }

    /// The text as XML holds it. A control character, which pasted text can bring and XML cannot hold, is a space, as PDFKit
    /// writes it in `/Contents`.
    private static func escaped(_ text: String) -> String {
        var escapedText = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": escapedText.append(contentsOf: "&amp;".unicodeScalars)
            case "<": escapedText.append(contentsOf: "&lt;".unicodeScalars)
            case ">": escapedText.append(contentsOf: "&gt;".unicodeScalars)
            case "\"": escapedText.append(contentsOf: "&quot;".unicodeScalars)
            case "\t", "\n", "\r": escapedText.append(scalar)
            default: escapedText.append(scalar.properties.generalCategory == .control ? " " : scalar)
            }
        }
        return String(escapedText)
    }

    // MARK: Reading

    /// What rich text says: its runs and the alignment its body or first paragraph sets.
    public struct Reading: Sendable, Equatable {
        public let runs: [PDFTextRun]
        public let alignment: PDFTextAlignment?
    }

    /// The runs of rich text, each starting from `defaults` (the box's `/DS` and `/DA`), or
    /// nil when the text is not well-formed or past the limits: the box then opens as its
    /// plain text.
    public static func reading(_ richText: String, defaults: PDFTextAttributes) -> Reading? {
        guard richText.utf16.count <= maximumUTF16Count, let data = richText.data(using: .utf8) else { return nil }
        let parser = XMLParser(data: data)
        let reader = RichTextReader(defaults: defaults)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), !reader.exceededLimits, reader.hasBody else { return nil }
        return Reading(runs: PDFTextRun.normalized(reader.runs), alignment: reader.alignment)
    }
}

/// Builds runs as `XMLParser` reports the elements of rich text. Each element's looks
/// inherit its parent's; `<b>`, `<i>` and `<u>` and the CSS of `style` change them.
private final class RichTextReader: NSObject, XMLParserDelegate {
    private var attributeStack: [PDFTextAttributes]
    private(set) var runs: [PDFTextRun] = []
    private(set) var alignment: PDFTextAlignment?
    private(set) var exceededLimits = false
    private(set) var hasBody = false
    private var paragraphCount = 0
    private var textUTF16Count = 0
    /// Line breaks of paragraphs and `<br/>` not yet written: each goes before the next text,
    /// in that text's looks, as a line break takes the looks of the line it starts.
    private var pendingLineBreaks = 0
    /// The spaces, tabs and line breaks of the file read since the last visible character. What follows them decides what
    /// they are: indentation of the file, or spaces of the text.
    private var heldWhitespace: [(text: String, attributes: PDFTextAttributes)] = []
    private var isInParagraph = false
    /// Whether the line of the box being read has text yet.
    private var lineHasText = false

    init(defaults: PDFTextAttributes) {
        attributeStack = [defaults]
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        guard attributeStack.count <= PDFTextBoxRichText.maximumNesting else {
            exceededLimits = true
            parser.abortParsing()
            return
        }
        let element = (qualifiedName ?? elementName).split(separator: ":").last.map(String.init)?.lowercased() ?? elementName
        var current = attributeStack.last ?? .plain
        switch element {
        case "body": hasBody = true
        case "p":
            endLine()
            if paragraphCount > 0 { pendingLineBreaks += 1 }
            paragraphCount += 1
            isInParagraph = true
        case "br":
            endLine()
            pendingLineBreaks += 1
        case "b": current.isBold = true
        case "i": current.isItalic = true
        case "u": current.isUnderlined = true
        case "a": current.link = attributes["href"].flatMap(URL.init(string:))
        default: break
        }
        let properties = PDFTextStyleDeclarations.properties(of: attributes["style"] ?? "")
        if alignment == nil, element == "body" || element == "p" { alignment = properties.alignment }
        attributeStack.append(properties.applied(to: current))
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        if attributeStack.count > 1 { attributeStack.removeLast() }
        let element = (qualifiedName ?? elementName).split(separator: ":").last.map(String.init)?.lowercased() ?? elementName
        guard element == "p" || element == "body" else { return }
        endLine()
        isInParagraph = false
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard attributeStack.count > 1 else { return }
        let attributes = attributeStack.last ?? .plain
        // The parser hands over text in pieces that may end anywhere, so spaces at both ends of a piece are held.
        for piece in Self.piecesByWhitespace(string) {
            if piece.isWhitespace {
                heldWhitespace.append((piece.text, attributes))
            } else {
                writeHeldWhitespace()
                write(piece.text, with: attributes)
            }
        }
    }

    /// `text` cut before and after each run of spaces that holds a line break, and at the spaces of its two ends. Spaces
    /// between words of one line stay in their piece.
    private static func piecesByWhitespace(_ text: String) -> [(text: String, isWhitespace: Bool)] {
        var pieces: [(text: String, isWhitespace: Bool)] = []
        var visible = ""
        var whitespace = ""
        for scalar in text.unicodeScalars {
            if isFileWhitespace(scalar) {
                whitespace.unicodeScalars.append(scalar)
                continue
            }
            if !whitespace.isEmpty {
                if visible.isEmpty || whitespace.unicodeScalars.contains(where: isLineBreak) {
                    if !visible.isEmpty { pieces.append((visible, false)) }
                    visible = ""
                    pieces.append((whitespace, true))
                } else {
                    visible += whitespace
                }
                whitespace = ""
            }
            visible.unicodeScalars.append(scalar)
        }
        if !visible.isEmpty { pieces.append((visible, false)) }
        if !whitespace.isEmpty { pieces.append((whitespace, true)) }
        return pieces
    }

    /// The white space of XML. A no-break space, which Acrobat writes for spaces in a row, is text.
    private static func isFileWhitespace(_ scalar: Unicode.Scalar) -> Bool { scalar == " " || scalar == "\t" || isLineBreak(scalar) }

    private static func isLineBreak(_ scalar: Unicode.Scalar) -> Bool { scalar == "\n" || scalar == "\r" }

    private var heldWhitespaceBreaksLine: Bool {
        heldWhitespace.contains { held in held.text.unicodeScalars.contains(where: Self.isLineBreak) }
    }

    /// Writes the spaces before visible text. Spaces around a line break of the file are one space between words and
    /// nothing at the start of a line, as XHTML reads them; spaces on one line are kept as they are, as Graphite writes them.
    private func writeHeldWhitespace() {
        guard let first = heldWhitespace.first else { return }
        if heldWhitespaceBreaksLine {
            if lineHasText { write(" ", with: first.attributes) }
        } else {
            for held in heldWhitespace { write(held.text, with: held.attributes) }
        }
        heldWhitespace.removeAll()
    }

    /// Ends a line of the box: spaces that end it are its text, but those around the file's own line breaks and between
    /// paragraphs are not.
    private func endLine() {
        if isInParagraph || lineHasText, !heldWhitespaceBreaksLine {
            for held in heldWhitespace { write(held.text, with: held.attributes) }
        }
        heldWhitespace.removeAll()
        lineHasText = false
    }

    private func write(_ text: String, with attributes: PDFTextAttributes) {
        append(String(repeating: "\n", count: pendingLineBreaks) + text, with: attributes)
        pendingLineBreaks = 0
        lineHasText = true
    }

    /// Line breaks of empty paragraphs at the end, in the looks the text ended with.
    func parserDidEndDocument(_ parser: XMLParser) {
        guard pendingLineBreaks > 0 else { return }
        append(String(repeating: "\n", count: pendingLineBreaks), with: runs.last?.attributes ?? attributeStack.first ?? .plain)
        pendingLineBreaks = 0
    }

    private func append(_ text: String, with attributes: PDFTextAttributes) {
        textUTF16Count += text.utf16.count
        guard textUTF16Count <= PDFTextBox.maximumTextUTF16Count, runs.count < PDFTextBox.maximumRunCount else {
            exceededLimits = true
            return
        }
        if let last = runs.last, last.attributes == attributes {
            runs[runs.count - 1].text += text
        } else {
            runs.append(PDFTextRun(text: text, attributes: attributes))
        }
    }
}
