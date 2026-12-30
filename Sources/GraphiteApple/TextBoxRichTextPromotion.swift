import Foundation
import GraphiteCore

/// Puts right in a file PDFKit wrote the texts it writes as names, and the rich text it does not write.
///
/// - PDFKit neither reads nor writes `/RC`, so Graphite's text box keeps its rich text under
///   `PDFPageManager.textBoxRichTextKey`; that key's name is replaced by `/RC`. A stale
///   `/RC` the box still had is left out, and so is Apple's markup copy of the annotation
///   (`/AAPL:AKExtras`), from which Apple's markup tools would rebuild the box with PDFKit's
///   default font instead of reading its keys. The formatted comments of another application go
///   the same way into an encrypted file (`PDFCarriedAnnotationEntries`).
/// - In a document read from a file, PDFKit takes text that starts with a slash for a name and
///   writes it as one, where the standard has a string: always `/DA`, and the `/Contents` of a
///   note, text box or marked text that starts with a path or a command (`/home/user/notes`).
///   Readers, PDFKit among them, then see no default appearance and no text at all. When a write
///   also rewrites the page tree, `/Contents` is a string, but the author, the titles of the
///   outline and the values of text fields are names. Each is written as the string it spells.
///
/// - Another application's annotation written under another kind gets its own back (`PDFAnnotationsSetAside`).
///
/// Every other byte of the object is copied as it is.
enum TextBoxRichTextPromotion {
    private static let richTextKey = PDFPageManager.textBoxRichTextKey.rawValue
    private static let standardRichTextKey = "RC"
    private static let markupDataKey = "AAPL:AKExtras"
    /// The keys whose value the standard has as text in every annotation: the default appearance, the text, the author
    /// and the subject.
    private static let annotationTextKeys = ["DA", "Contents", "T", "Subj"]
    /// The texts of a form field: its name, its description and its name when exported.
    private static let fieldTextKeys = ["DA", "T", "TU", "TM"]
    /// The value and the default value, which are text in a text or choice field; a button's are names.
    private static let fieldValueKeys = ["V", "DV"]

    /// Whether the dictionary is one this repair changes: an annotation with rich text, an annotation, a form field or an
    /// outline entry whose text is a name, or an annotation set aside for the write.
    static func needsRepair(_ dictionary: PDFSyntaxDictionary) -> Bool {
        isAnnotation(dictionary) && holdsRichText(dictionary)
            || hasTextWrittenAsName(dictionary) || PDFAnnotationsSetAside.standardKind(of: dictionary) != nil
    }

    private static func isAnnotation(_ dictionary: PDFSyntaxDictionary) -> Bool {
        guard case .name? = dictionary.entries["Subtype"] else { return false }
        return dictionary.entries["Rect"] != nil
    }

    /// The keys of the dictionary whose value the standard has as text.
    private static func textKeys(of dictionary: PDFSyntaxDictionary) -> [String] {
        var keys = isAnnotation(dictionary) ? annotationTextKeys : []
        if case .name(let fieldType)? = dictionary.entries["FT"] {
            keys += fieldTextKeys.filter { key in !keys.contains(key) }
            if fieldType == "Tx" || fieldType == "Ch" { keys += fieldValueKeys }
        }
        // An outline entry names no type of its own.
        if case .reference? = dictionary.entries["Parent"], dictionary.entries["Type"] == nil, dictionary.entries["Subtype"] == nil { keys.append("Title") }
        return keys
    }

    static func holdsRichText(_ dictionary: PDFSyntaxDictionary) -> Bool {
        guard case .string? = dictionary.entries[richTextKey] else { return false }
        return true
    }

    private static func hasTextWrittenAsName(_ dictionary: PDFSyntaxDictionary) -> Bool {
        textKeys(of: dictionary).contains { key in
            guard case .name? = dictionary.entries[key] else { return false }
            return true
        }
    }

    /// The objects' new bytes, by object number, and how many had their rich text named `/RC`.
    /// - Parameter isEncrypted: Whether the file is: a text written as a name then stays one, as the string would have to be
    ///   encrypted.
    static func find(in candidates: Set<Int>, isEncrypted: Bool, objects: (Int) -> (generation: Int, range: Range<Int>)?,
                     bytes: UnsafeRawBufferPointer) -> (replacements: [Int: Data], richTextsNamed: Int) {
        var replacements: [Int: Data] = [:]
        var richTextsNamed = 0
        for number in candidates {
            guard let object = objects(number) else { continue }
            var scanner = PDFSyntaxScanner(bytes: bytes)
            scanner.position = object.range.lowerBound
            guard scanner.readUnsignedInteger() == number, scanner.readUnsignedInteger() == object.generation, scanner.readKeyword() == "obj",
                  case .dictionary(let annotation)? = scanner.readValue(), scanner.streamDataStart(before: object.range.upperBound) == nil,
                  needsRepair(annotation) else { continue }
            let richTextCuts = richTextCuts(in: annotation, object: object.range, bytes: bytes)
            let kindCut = PDFAnnotationsSetAside.restoration(of: annotation).map { change in Cut(range: change.range, insertion: change.insertion) }
            let cuts = (richTextCuts + (isEncrypted ? [] : textCuts(in: annotation, object: object.range)) + [kindCut].compactMap(\.self))
                .sorted { first, second in first.range.lowerBound < second.range.lowerBound }
            guard !cuts.isEmpty,
                  zip(cuts, cuts.dropFirst()).allSatisfy({ earlier, later in earlier.range.upperBound <= later.range.lowerBound }) else { continue }
            if !richTextCuts.isEmpty { richTextsNamed += 1 }
            var objectBytes = Data()
            var copiedUpTo = object.range.lowerBound
            for cut in cuts {
                objectBytes.append(Data(UnsafeRawBufferPointer(rebasing: bytes[copiedUpTo..<cut.range.lowerBound])))
                objectBytes.append(cut.insertion)
                copiedUpTo = cut.range.upperBound
            }
            objectBytes.append(Data(UnsafeRawBufferPointer(rebasing: bytes[copiedUpTo..<object.range.upperBound])))
            replacements[number] = objectBytes
        }
        return (replacements, richTextsNamed)
    }

    private struct Cut {
        let range: Range<Int>
        let insertion: Data
    }

    /// The rich text's key renamed `/RC`, a stale `/RC` and Apple's markup copy left out.
    private static func richTextCuts(in annotation: PDFSyntaxDictionary, object: Range<Int>, bytes: UnsafeRawBufferPointer) -> [Cut] {
        let keyToken = Array(("/" + richTextKey).utf8)
        guard holdsRichText(annotation), let keyStart = annotation.entryRanges[richTextKey]?.lowerBound, keyStart + keyToken.count <= object.upperBound,
              (0..<keyToken.count).allSatisfy({ offset in bytes[keyStart + offset] == keyToken[offset] }) else { return [] }
        let removed = [standardRichTextKey, markupDataKey].compactMap { key in annotation.entryRanges[key] }
            .filter { range in object.contains(range.lowerBound) && range.upperBound <= object.upperBound }
        return removed.map { range in Cut(range: range, insertion: Data()) }
            + [Cut(range: keyStart..<(keyStart + keyToken.count), insertion: Data(("/" + standardRichTextKey).utf8))]
    }

    /// Text written as a name, written as the string it spells.
    private static func textCuts(in annotation: PDFSyntaxDictionary, object: Range<Int>) -> [Cut] {
        textKeys(of: annotation).compactMap { key in
            guard case .name(let spelled)? = annotation.entries[key], let valueRange = annotation.sourceRanges[key],
                  object.contains(valueRange.lowerBound), valueRange.upperBound <= object.upperBound else { return nil }
            return Cut(range: valueRange, insertion: Data(stringToken(for: text(spelledBy: spelled)).utf8))
        }
    }

    /// The text as a PDF string: between parentheses when it is printable ASCII and line breaks, else as the hexadecimal
    /// digits of its UTF-16.
    private static func stringToken(for text: String) -> String {
        guard text.utf8.allSatisfy({ byte in (0x20...0x7E).contains(byte) || byte == 0x0A || byte == 0x0D }) else {
            let digits = text.utf16.map { unit in
                let unitDigits = String(unit, radix: 16, uppercase: true)
                return String(repeating: "0", count: 4 - unitDigits.count) + unitDigits
            }
            return "<FEFF" + digits.joined() + ">"
        }
        let escaped = text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "(", with: "\\(")
            .replacingOccurrences(of: ")", with: "\\)").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\r", with: "\\r")
        return "(" + escaped + ")"
    }

    /// The text PDFKit wrote as this name, read once (its `#xx` escapes decoded, its slash left out).
    ///
    /// PDFKit escapes the text's signs a second time (`Helvetica#232014#2320Tf`), except when the write rewrites the page
    /// tree; the name read once is then the text itself, whose own `#41` must not become an `A`. Escaped twice, the name
    /// read once has every sign a name cannot hold still escaped, in capital digits, and nothing else.
    static func text(spelledBy name: String) -> String {
        var decoded: [UInt8] = [UInt8(ascii: "/")]
        let bytes = Array(name.utf8)
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "#") {
                guard index + 2 < bytes.count, let high = capitalHexadecimalDigit(bytes[index + 1]), let low = capitalHexadecimalDigit(bytes[index + 2]),
                      needsEscapeInName(high << 4 | low) else { return "/" + name }
                decoded.append(high << 4 | low)
                index += 3
            } else {
                guard !needsEscapeInName(bytes[index]) else { return "/" + name }
                decoded.append(bytes[index])
                index += 1
            }
        }
        return String(decoding: decoded, as: UTF8.self)
    }

    private static func capitalHexadecimalDigit(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }

    /// The bytes PDFKit writes as `#xx` in a name: whitespace, control characters, delimiters, `#` and all beyond ASCII.
    private static func needsEscapeInName(_ byte: UInt8) -> Bool {
        byte <= 0x20 || byte >= 0x7F || "#%()<>[]{}/".utf8.contains(byte)
    }
}
