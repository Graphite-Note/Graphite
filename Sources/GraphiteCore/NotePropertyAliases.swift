/**
 * File: NotePropertyAliases.swift
 * -------------------------------
 * Layer: Core
 * Description: YAML anchors and aliases (`status: &a todo`, `also: *a`) while one property changes: an alias whose anchor
 *              goes with the change is written out as the value it stood for, in its place, so every other line and comment
 *              of the properties stays as it is written.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import Yams

extension NoteProperties {
    /// More text than anyone's aliases stand for; YAML with more is left to the full rewrite.
    private static let maximumLengthWrittenOut = 65_536

    /// Which aliases of the YAML a change writes out.
    enum WrittenOutAliases {
        /// Those inside the properties that change, so their lines read on their own.
        case insideChangedProperties
        /// Also those of the anchors that the properties that change hold.
        case andThoseOfTheirAnchors
    }

    /// `splicedYAML`, with an alias written out as its value where the change takes its anchor away, or is made to it.
    static func splicedYAMLKeepingAliases(_ yaml: String, with properties: [NoteProperty], declaredTypes: [String: PropertyType],
                                                  lineEnding: String) -> String? {
        func spliced(_ source: String) -> String? { splicedYAML(source, with: properties, declaredTypes: declaredTypes, lineEnding: lineEnding) }
        guard let source = writingOutAliases(.insideChangedProperties, in: yaml, changing: properties, declaredTypes: declaredTypes) else {
            return spliced(yaml) ?? writingOutAliases(.andThoseOfTheirAnchors, in: yaml, changing: properties, declaredTypes: declaredTypes).flatMap(spliced)
        }
        return spliced(source) ?? writingOutAliases(.andThoseOfTheirAnchors, in: yaml, changing: properties, declaredTypes: declaredTypes).flatMap(spliced)
            ?? spliced(yaml)
    }

    /// `yaml` with some of its aliases as the values they stand for; nil when there is none to write out, and where the
    /// result would not read as the same properties.
    static func writingOutAliases(_ aliases: WrittenOutAliases, in yaml: String, changing properties: [NoteProperty],
                                  declaredTypes: [String: PropertyType]) -> String? {
        guard yaml.utf8.contains(UInt8(ascii: "*")), yaml.utf8.contains(UInt8(ascii: "&")) else { return nil }
        let source = yaml as NSString
        let aliasNames = names(of: aliasPattern, in: source, range: NSRange(location: 0, length: source.length))
        guard !aliasNames.isEmpty, let entries = mappingEntries(ofYAML: yaml), let written = parse(yaml, declaredTypes: declaredTypes) else { return nil }
        let newValues = Dictionary(properties.map { property in (property.key, property.value) }, uniquingKeysWith: { firstValue, _ in firstValue })
        let changedProperties = written.filter { property in newValues[property.key].map { value in !isSameValue(value, property.value) } ?? true }
        let changedKeys = Set(changedProperties.map(\.key))
        let changedRanges = ranges(of: changedKeys, among: entries, in: source)
        let anchors = aliases == .insideChangedProperties ? [] : changedRanges.flatMap { range in names(of: anchorPattern, in: source, range: range) }
        let anchorNames = Set(anchors.map(\.name))
        let changedAliases = aliasNames.filter { alias in
            anchorNames.contains(alias.name) || changedRanges.contains { range in NSLocationInRange(alias.range.location, range) }
        }
        let writtenAliases = aliasesOutsideText(changedAliases, in: source)
        guard !writtenAliases.isEmpty else { return nil }
        let anchorPlaces = names(of: anchorPattern, in: source, range: NSRange(location: 0, length: source.length))
        var values: [Int: String] = [:]
        let result = NSMutableString(string: source)
        // From the last to the first, so the places before stay where they are.
        for alias in writtenAliases.reversed() {
            // Aliases under the same anchor stand for the same value, which is read once.
            let anchorBefore = anchorPlaces.last { anchor in anchor.name == alias.name && anchor.range.location < alias.range.location }
            guard let anchorPlace = anchorBefore?.range.location,
                  let value = values[anchorPlace] ?? value(ofAnchor: alias.name, in: source.substring(to: alias.range.location)) else { return nil }
            values[anchorPlace] = value
            result.replaceCharacters(in: alias.range, with: value)
            guard result.length <= source.length + maximumLengthWrittenOut else { return nil }
        }
        guard let resultProperties = parse(result as String, declaredTypes: declaredTypes),
              resultProperties.map(\.key) == written.map(\.key),
              zip(resultProperties, written).allSatisfy({ property, writtenProperty in isSameValue(property.value, writtenProperty.value) }) else { return nil }
        return result as String
    }

    /// Those of `aliases` that YAML reads as aliases; the others are words of a comment or of a text.
    private static func aliasesOutsideText(_ aliases: [(name: String, range: NSRange)], in yaml: NSString) -> [(name: String, range: NSRange)] {
        // Each alias becomes a plain text of its own, which is then a whole value or key only where the alias was one.
        let placeholder = "graphite-alias-"
        guard !aliases.isEmpty, !yaml.contains(placeholder) else { return [] }
        let marked = NSMutableString(string: yaml)
        for (index, alias) in aliases.enumerated().reversed() { marked.replaceCharacters(in: alias.range, with: placeholder + String(index)) }
        var indexes: Set<Int> = []
        var pendingNodes = (mappingEntries(ofYAML: marked as String) ?? []).flatMap { entry in [entry.key, entry.value] }
        while let node = pendingNodes.popLast() {
            switch node {
            case .scalar(let scalar):
                guard scalar.style == .plain, scalar.string.hasPrefix(placeholder),
                      let index = Int(scalar.string.dropFirst(placeholder.count)) else { continue }
                indexes.insert(index)
            case .sequence(let sequence): pendingNodes += Array(sequence)
            case .mapping(let mapping): pendingNodes += mapping.flatMap { key, value in [key, value] }
            case .alias: break
            }
        }
        return aliases.indices.filter(indexes.contains).map { index in aliases[index] }
    }

    /// The lines of the entries with `keys`, each up to the next entry's.
    private static func ranges(of keys: Set<String>, among entries: [(key: Node, value: Node)], in yaml: NSString) -> [NSRange] {
        var lineStarts: [Int] = []
        yaml.enumerateSubstrings(in: NSRange(location: 0, length: yaml.length), options: [.byLines, .substringNotRequired]) { _, _, enclosingRange, _ in
            lineStarts.append(enclosingRange.location)
        }
        let starts = entries.map { entry in
            guard let mark = entry.key.mark, mark.line - 1 < lineStarts.count else { return yaml.length }
            return lineStarts[mark.line - 1]
        }
        return entries.indices.compactMap { position in
            guard let key = entries[position].key.string, keys.contains(key) else { return nil }
            let end = position + 1 < starts.count ? starts[position + 1] : yaml.length
            return end > starts[position] ? NSRange(location: starts[position], length: end - starts[position]) : nil
        }
    }

    private static let anchorPattern = NotePropertyAliasesPattern.anchor.compiled()
    private static let aliasPattern = NotePropertyAliasesPattern.alias.compiled()

    /// The names of the anchors or aliases that `pattern` finds, each with its place, the `&` or `*` included. Comments and
    /// quoted text can hold such words too.
    private static func names(of pattern: NSRegularExpression, in yaml: NSString, range: NSRange) -> [(name: String, range: NSRange)] {
        pattern.matches(in: yaml as String, range: range).map { match in (yaml.substring(with: match.range(at: 1)), match.range) }
    }

    /// The value the anchor `name` has at the end of `yaml`, on one line; nil where it cannot be read.
    private static func value(ofAnchor name: String, in yaml: String) -> String? {
        // The alias's own line is cut off before it; the entries above hold the anchor, unless it is in the same property.
        let lineStart = (yaml as NSString).lineRange(for: NSRange(location: (yaml as NSString).length, length: 0)).location
        let reading = (yaml as NSString).substring(to: lineStart) + "graphite alias: *" + name + "\n"
        return mappingEntries(ofYAML: reading)?.last.map { entry in inlineText(of: entry.value) }
    }

    /// The value on one line, a list as `[a, b]` and properties of its own as `{a: 1, b: 2}`.
    private static func inlineText(of node: Node) -> String {
        switch node {
        case .scalar(let scalar): inlineText(of: scalar)
        case .sequence(let sequence): "[" + sequence.map(inlineText).joined(separator: ", ") + "]"
        case .mapping(let mapping): "{" + mapping.map { key, value in inlineText(of: key) + ": " + inlineText(of: value) }.joined(separator: ", ") + "}"
        case .alias(let alias): "*" + alias.anchor.rawValue // Composing resolves every alias, so there is none left.
        }
    }

    /// The scalar on one line, quoted unless its type comes from its text: a plain `12` or date keeps its type, and the text
    /// `!!str 007` its zeros.
    private static func inlineText(of scalar: Node.Scalar) -> String {
        let text = scalar.string
        guard isReadByValue(scalar) || scalar.style == .plain && !isTextByItsTag(scalar),
              !text.contains(where: { character in character.isNewline || ",[]{}".contains(character) }) else { return quoted(text) }
        return text.isEmpty ? "null" : text
    }

    /// Whether only its tag keeps an unquoted scalar from being a number, a date or a checkbox: `!!str 007`. Other plain
    /// text can have the text tag as well, once Yams has compared it.
    static func isTextByItsTag(_ scalar: Node.Scalar) -> Bool {
        scalar.style == .plain && !isReadByValue(scalar) && Resolver.default.resolveTag(of: Node(scalar.string)) != .str
    }

    /// Yams writes no tag, so the text `!!str 007` gets quotes: without them it would be a number. Text that ends in blank
    /// lines gets them too: as a block of lines, Yams writes `...` after it, which ends the note's properties there.
    static func withTextThatNeedsThemInQuotes(_ node: Node) -> Node {
        switch node {
        case .scalar(var scalar):
            guard isTextByItsTag(scalar) || scalar.string.hasSuffix("\n\n") || scalar.string == "\n" else { return node }
            scalar.style = .doubleQuoted
            return .scalar(scalar)
        case .sequence(var sequence):
            for index in sequence.indices { sequence[index] = withTextThatNeedsThemInQuotes(sequence[index]) }
            return .sequence(sequence)
        case .mapping(let mapping):
            let pairs = mapping.map { key, value in (withTextThatNeedsThemInQuotes(key), withTextThatNeedsThemInQuotes(value)) }
            return .mapping(Node.Mapping(pairs, mapping.tag, mapping.style))
        case .alias:
            return node
        }
    }
}

/// The constant patterns of `NoteProperties.writingOutAliases`; `StaticPatternTests` compiles every case.
enum NotePropertyAliasesPattern: String, StaticPatternSet {
    case anchor = #"(?<![^\s\[\]{},:-])&([A-Za-z0-9_\-]+)(?![^\s\[\]{},:])"#
    case alias = #"(?<![^\s\[\]{},:-])\*([A-Za-z0-9_\-]+)(?![^\s\[\]{},:])"#
}
