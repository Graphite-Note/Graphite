/**
 * File: SVGDocumentCheck.swift
 * ----------------------------
 * Layer: Apple
 * Description: Finds, before an SVG file from another app is drawn, what would end the app: parts that contain
 *              themselves, copies of copies without end, nesting deeper than the drawing code can follow, sizes beyond
 *              any number of pixels.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import Foundation

/// SwiftDraw draws a part each time a `use`, a mask or a pattern names it, and follows a part that names itself until the
/// stack is full, which ends the app. A library shows every SVG file of a folder, so such a file is refused here first.
final class SVGDocumentCheck: NSObject, XMLParserDelegate {
    /// Elements inside elements. Drawing 300 worked and 1,000 filled the stack of a background thread, 512 KB.
    static let maximumNesting = 250
    /// Parts named by parts named by parts. 60 filled that stack in a debug build when they were patterns.
    static let maximumReferenceNesting = 24
    /// Elements drawn, each copy counted: about two seconds of work. A file that writes out more than this without copies is drawn.
    static let maximumDrawnElements = 100_000
    /// Wider or higher than this is a damaged number; SwiftDraw turns it into a whole number and 1e19 has none.
    private static let maximumSideLength = 1e12

    /// Parts that are drawn only where something names them.
    private static let partsDrawnByReference: Set<String> = [
        "defs", "mask", "pattern", "clipPath", "symbol", "marker", "filter", "linearGradient", "radialGradient",
    ]
    private static let namespaces: Set<String> = ["http://www.w3.org/2000/svg", ""]

    private struct Element {
        let name: String
        let identifier: String?
        let classNames: [String]
        var children: [Int] = []
        /// The identifiers this element's own attributes name.
        var referencedIdentifiers: [String]
    }

    /// What drawing one element takes, everything it contains and names included.
    private struct DrawingWork {
        var drawnElements = 1
        var nesting = 1
        var referenceNesting = 0
    }

    private var elements: [Element] = []
    private var openElements: [Int] = []
    private var elementsByIdentifier: [String: [Int]] = [:]
    private var styleSheetText = ""
    private var foundError: SVGImageRenderingError?

    private var identifiersByStyleSelector: [String: [String]] = [:]
    private var workByElement: [Int: DrawingWork] = [:]
    private var elementsBeingMeasured: Set<Int> = []

    /// Throws when the file is not XML or drawing it could end the app. Returns how many elements are drawn, each copy counted.
    @discardableResult
    static func check(_ fileData: Data) throws -> Int {
        let documentCheck = SVGDocumentCheck()
        let parser = XMLParser(data: fileData)
        parser.shouldProcessNamespaces = true
        parser.delegate = documentCheck
        let isXML = parser.parse()
        if let foundError = documentCheck.foundError { throw foundError }
        guard isXML, !documentCheck.elements.isEmpty else { throw SVGImageRenderingError.unreadable }
        documentCheck.identifiersByStyleSelector = referencedIdentifiers(inStyleSheet: documentCheck.styleSheetText)
        let work = try documentCheck.measuredWork(ofElement: 0, nesting: 1)
        guard work.drawnElements <= max(maximumDrawnElements, documentCheck.elements.count) else { throw SVGImageRenderingError.tooLarge }
        return work.drawnElements
    }

    // MARK: Reading the elements

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        guard Self.namespaces.contains(namespaceURI ?? "") else { return }
        if elementName == "svg", !Self.hasUsableSize(attributes) { stop(parser, because: .tooLarge) }
        if openElements.count >= Self.maximumNesting { stop(parser, because: .tooLarge) }
        var referencedIdentifiers = Self.referencedIdentifiers(inStyle: attributes["style"] ?? "")
        if elementName == "use", let address = attributes["xlink:href"] ?? attributes["href"], let identifier = Self.identifier(ofAddress: address) {
            referencedIdentifiers.append(identifier)
        }
        for name in ["fill", "mask"] {
            if let value = attributes[name], let identifier = Self.identifier(ofFunction: value) { referencedIdentifiers.append(identifier) }
        }
        let position = elements.count
        elements.append(Element(name: elementName, identifier: attributes["id"], classNames: (attributes["class"] ?? "").split(separator: " ").map(String.init),
                                referencedIdentifiers: referencedIdentifiers))
        if let identifier = attributes["id"] { elementsByIdentifier[identifier, default: []].append(position) }
        if let parent = openElements.last { elements[parent].children.append(position) }
        openElements.append(position)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        guard Self.namespaces.contains(namespaceURI ?? "") else { return }
        openElements.removeLast()
    }

    func parser(_ parser: XMLParser, foundCharacters characters: String) {
        guard let element = openElements.last, elements[element].name == "style" else { return }
        styleSheetText += characters
    }

    private func stop(_ parser: XMLParser, because error: SVGImageRenderingError) {
        if foundError == nil { foundError = error }
        parser.abortParsing()
    }

    // MARK: Following the references

    private func measuredWork(ofElement position: Int, nesting: Int) throws -> DrawingWork {
        if let work = workByElement[position] { return work }
        guard elementsBeingMeasured.insert(position).inserted else { throw SVGImageRenderingError.refersToItself }
        guard nesting <= Self.maximumNesting else { throw SVGImageRenderingError.tooLarge }
        var work = DrawingWork()
        for child in elements[position].children where !Self.partsDrawnByReference.contains(elements[child].name) {
            try add(measuredWork(ofElement: child, nesting: nesting + 1), isReference: false, to: &work)
        }
        for part in Set(referencedIdentifiers(ofElement: position)).flatMap({ identifier in elementsByIdentifier[identifier] ?? [] }) {
            try add(measuredWork(ofElement: part, nesting: nesting + 1), isReference: true, to: &work)
        }
        elementsBeingMeasured.remove(position)
        workByElement[position] = work
        return work
    }

    private func add(_ part: DrawingWork, isReference: Bool, to work: inout DrawingWork) throws {
        work.nesting = max(work.nesting, part.nesting + 1)
        work.referenceNesting = max(work.referenceNesting, part.referenceNesting + (isReference ? 1 : 0))
        guard work.nesting <= Self.maximumNesting, work.referenceNesting <= Self.maximumReferenceNesting else { throw SVGImageRenderingError.tooLarge }
        // Copies of copies grow past any whole number; the sum stops well above what is refused.
        work.drawnElements = min(work.drawnElements + part.drawnElements, Int(Int32.max))
    }

    private func referencedIdentifiers(ofElement position: Int) -> [String] {
        let element = elements[position]
        guard !identifiersByStyleSelector.isEmpty else { return element.referencedIdentifiers }
        var selectors = [element.name] + element.classNames.map { name in "." + name }
        if let identifier = element.identifier { selectors.append("#" + identifier) }
        return element.referencedIdentifiers + selectors.flatMap { selector in identifiersByStyleSelector[selector] ?? [] }
    }

    // MARK: Reading attributes and styles

    private static func hasUsableSize(_ attributes: [String: String]) -> Bool {
        [attributes["width"], attributes["height"], attributes["viewBox"]].compactMap { text in text }.allSatisfy { text in
            let scanner = Scanner(string: text)
            scanner.charactersToBeSkipped = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ","))
            while let number = scanner.scanDouble() {
                guard abs(number) <= maximumSideLength else { return false }
            }
            return true
        }
    }

    /// The identifiers named by the rules of a style sheet, by the selector of the rule, such as `.shaded`.
    private static func referencedIdentifiers(inStyleSheet text: String) -> [String: [String]] {
        guard text.contains("url(") else { return [:] }
        let withoutComments = text.components(separatedBy: "/*").enumerated().map { index, part in
            index == 0 ? part : part.components(separatedBy: "*/").dropFirst().joined(separator: "*/")
        }.joined()
        var identifiers: [String: [String]] = [:]
        for rule in withoutComments.components(separatedBy: "}") {
            // A rule inside `@media { … }` has a brace before its selectors.
            let parts = rule.components(separatedBy: "{")
            guard parts.count >= 2, let style = parts.last else { continue }
            let named = referencedIdentifiers(inStyle: style)
            guard !named.isEmpty else { continue }
            for selector in parts[parts.count - 2].components(separatedBy: ",") {
                identifiers[selector.trimmingCharacters(in: .whitespacesAndNewlines), default: []] += named
            }
        }
        return identifiers
    }

    /// The identifiers a style such as `fill: url(#dots); mask: url(#edge)` names.
    private static func referencedIdentifiers(inStyle style: String) -> [String] {
        guard style.contains("url(") else { return [] }
        return style.components(separatedBy: ";").compactMap { declaration in
            guard let colon = declaration.firstIndex(of: ":"),
                  ["fill", "mask"].contains(declaration[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
            return identifier(ofFunction: String(declaration[declaration.index(after: colon)...]))
        }
    }

    /// `dots` of `url(#dots)`.
    private static func identifier(ofFunction value: String) -> String? {
        guard let start = value.range(of: "url("), let end = value.range(of: ")", range: start.upperBound..<value.endIndex) else { return nil }
        return identifier(ofAddress: value[start.upperBound..<end.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " \t\r\n\"'")))
    }

    /// `dots` of `#dots`.
    private static func identifier(ofAddress address: String) -> String? {
        guard let numberSign = address.firstIndex(of: "#") else { return nil }
        let fragment = String(address[address.index(after: numberSign)...])
        return fragment.removingPercentEncoding ?? fragment
    }
}
