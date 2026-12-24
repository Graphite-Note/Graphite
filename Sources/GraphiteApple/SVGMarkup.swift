/**
 * File: SVGMarkup.swift
 * ---------------------
 * Layer: Apple
 * Description: The tags of an SVG file with their places in it, so some can be changed and every other byte kept.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
import Foundation

/// The tags of an SVG file that is well-formed XML (`SVGDocumentCheck` has read it). Comments, character data, processing
/// instructions and the document type are passed over.
struct SVGMarkup {
    struct Attribute: Hashable {
        let name: String
        /// With its quotes, as the file has it.
        let quotedValue: String

        init(name: String, quotedValue: String) {
            self.name = name
            self.quotedValue = quotedValue
        }

        init(styleDeclarations: [Attribute]) {
            let quote = styleDeclarations.first?.quotedValue.prefix(1) ?? "\""
            let declarations = styleDeclarations.map { declaration in declaration.quotedValue.dropFirst().dropLast() }.joined(separator: ";")
            self.init(name: "style", quotedValue: "\(quote)\(declarations)\(quote)")
        }

        var markup: String { "\(name)=\(quotedValue)" }

        /// Each declaration of a style as a style of its own.
        var styleDeclarations: [Attribute] {
            let quote = quotedValue.prefix(1)
            var declarations: [String] = []
            var isInsideEntity = false
            for part in quotedValue.dropFirst().dropLast().split(separator: ";") {
                if isInsideEntity, let declaration = declarations.popLast() {
                    declarations.append("\(declaration);\(part)")
                } else {
                    declarations.append(String(part))
                }
                // The semicolon after `&width` ends the entity and not the declaration.
                isInsideEntity = part.lastIndex(of: "&").map { start in !part[start...].contains { sign in sign.isWhitespace } } ?? false
            }
            if isInsideEntity, let declaration = declarations.popLast() { declarations.append(declaration + ";") }
            return declarations.map { declaration in Attribute(name: name, quotedValue: "\(quote)\(declaration)\(quote)") }
        }
    }

    struct Tag {
        enum Kind { case start, end, emptyElement }
        /// Its place in the file, from `<` to `>`.
        let range: Range<Int>
        let kind: Kind
        var name: String { didSet { isChanged = true } }
        private(set) var attributes: [Attribute]
        /// A tag no one changed is written as the file has it.
        fileprivate(set) var isChanged = false

        init(range: Range<Int>, kind: Kind, name: String, attributes: [Attribute]) {
            self.range = range
            self.kind = kind
            self.name = name
            self.attributes = attributes
        }

        /// An attribute's value without its quotes, as the file writes it.
        func text(of attributeName: String) -> String? {
            attributes.first { attribute in attribute.name == attributeName }.map { attribute in String(attribute.quotedValue.dropFirst().dropLast()) }
        }

        mutating func changeAttributes(_ change: ([Attribute]) -> [Attribute]) {
            let changed = change(attributes)
            guard changed != attributes else { return }
            attributes = changed
            isChanged = true
        }

        private var nameAndAttributes: String { ([name] + attributes.map(\.markup)).joined(separator: " ") }
        /// The element alone, without what it contains.
        var emptyElementMarkup: String { "<\(nameAndAttributes)/>" }
        fileprivate var markup: String {
            switch kind {
            case .start: "<\(nameAndAttributes)>"
            case .end: "</\(name)>"
            case .emptyElement: emptyElementMarkup
            }
        }
    }

    private let original: Data
    var tags: [Tag]

    init(_ fileData: Data) {
        original = Data(fileData)
        tags = original.withUnsafeBytes { bytes in
            var scanner = SVGTagScanner(bytes: bytes)
            return scanner.tags()
        }
    }

    /// Every namespace the file declares, on whichever element, as attributes; a prefix declared twice has its first.
    var namespaceDeclarations: String {
        var declarations: [String: String] = [:]
        for attribute in tags.flatMap(\.attributes) where attribute.name.hasPrefix("xmlns") && declarations[attribute.name] == nil {
            declarations[attribute.name] = attribute.markup
        }
        return declarations.values.sorted().map { declaration in " " + declaration }.joined()
    }

    /// The file with its changed tags.
    var fileData: Data {
        var written = Data()
        var position = 0
        for tag in tags where tag.isChanged {
            written.append(original[position..<tag.range.lowerBound])
            written.append(Data(tag.markup.utf8))
            position = tag.range.upperBound
        }
        written.append(original[position...])
        return written
    }

    /// Renames the element whose start is the tag at `position`, its end with it.
    mutating func renameElement(at position: Int, to name: String) {
        let isStart = tags[position].kind == .start
        tags[position].name = name
        guard isStart else { return }
        var depth = 0
        for laterPosition in position..<tags.count {
            switch tags[laterPosition].kind {
            case .start: depth += 1
            case .end: depth -= 1
            case .emptyElement: break
            }
            if depth == 0 {
                tags[laterPosition].name = name
                return
            }
        }
    }
}

/// Finds the tags in the bytes of an XML file. In UTF-8 no byte of a longer character looks like one of the signs it looks for.
private struct SVGTagScanner {
    let bytes: UnsafeRawBufferPointer
    private var position = 0

    init(bytes: UnsafeRawBufferPointer) { self.bytes = bytes }

    mutating func tags() -> [SVGMarkup.Tag] {
        var tags: [SVGMarkup.Tag] = []
        while skip(to: "<") {
            if starts(with: "<!--") {
                skip(past: "-->")
            } else if starts(with: "<![CDATA[") {
                skip(past: "]]>")
            } else if starts(with: "<?") {
                skip(past: "?>")
            } else if starts(with: "<!") {
                skipDocumentType()
            } else if let tag = readTag() {
                tags.append(tag)
            }
        }
        return tags
    }

    private mutating func readTag() -> SVGMarkup.Tag? {
        let start = position
        position += 1
        let isEnd = starts(with: "/")
        if isEnd { position += 1 }
        let name = readName()
        var attributes: [SVGMarkup.Attribute] = []
        while position < bytes.count {
            skipSpaces()
            if starts(with: "/>") {
                position += 2
                return SVGMarkup.Tag(range: start..<position, kind: .emptyElement, name: name, attributes: attributes)
            }
            if starts(with: ">") {
                position += 1
                return SVGMarkup.Tag(range: start..<position, kind: isEnd ? .end : .start, name: name, attributes: attributes)
            }
            guard let attribute = readAttribute() else { return nil }
            attributes.append(attribute)
        }
        return nil
    }

    private mutating func readAttribute() -> SVGMarkup.Attribute? {
        let name = readName()
        skipSpaces()
        guard !name.isEmpty, starts(with: "=") else { return nil }
        position += 1
        skipSpaces()
        guard position < bytes.count, bytes[position] == UInt8(ascii: "\"") || bytes[position] == UInt8(ascii: "'") else { return nil }
        let start = position
        guard let end = bytes[(start + 1)...].firstIndex(of: bytes[start]) else { return nil }
        position = end + 1
        return SVGMarkup.Attribute(name: name, quotedValue: text(start..<position))
    }

    private mutating func readName() -> String {
        let start = position
        while position < bytes.count, !Self.isSpace(bytes[position]), !Self.nameEnds.contains(bytes[position]) { position += 1 }
        return text(start..<position)
    }

    /// The document type ends at its `>`, which is not one of the declarations inside its brackets.
    private mutating func skipDocumentType() {
        var isInsideBrackets = false
        while position < bytes.count {
            let byte = bytes[position]
            position += 1
            if byte == UInt8(ascii: "[") { isInsideBrackets = true }
            if byte == UInt8(ascii: "]") { isInsideBrackets = false }
            if byte == UInt8(ascii: ">"), !isInsideBrackets { return }
        }
    }

    private static let nameEnds = Set("=/>".utf8)
    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }

    private func text(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }

    private func starts(with sign: StaticString) -> Bool {
        let length = sign.utf8CodeUnitCount
        guard position + length <= bytes.count else { return false }
        return (0..<length).allSatisfy { offset in bytes[position + offset] == sign.utf8Start[offset] }
    }

    private mutating func skipSpaces() {
        while position < bytes.count, Self.isSpace(bytes[position]) { position += 1 }
    }

    private mutating func skip(to sign: StaticString) -> Bool {
        while position < bytes.count {
            if starts(with: sign) { return true }
            position += 1
        }
        return false
    }

    private mutating func skip(past sign: StaticString) {
        if skip(to: sign) { position += sign.utf8CodeUnitCount }
    }
}
