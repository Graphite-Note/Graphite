/**
 * File: FrontmatterCheck.swift
 * ----------------------------
 * Layer: Core
 * Description: Why a note's properties cannot be read, and which of them do not fit the type the vault gives them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import Yams

/// Why a note's frontmatter holds no properties although it is not empty.
public enum FrontmatterProblem: Equatable, Sendable {
    /// - Parameter reason: The YAML reader's own words.
    case invalidYAML(reason: String)
    /// A list or a lone value, which has no property names.
    case notAMapping
    /// Nested, or repeating itself through aliases, beyond what is read safely.
    case tooComplex
}

public enum FrontmatterCheck {
    /// The first problem of a note's frontmatter with its place in the note; nil for a note whose properties can be read, or
    /// that has none.
    public static func problem(inNoteText noteText: String, lines: TextLines) -> (problem: FrontmatterProblem, place: TextPlace)? {
        guard let yaml = yaml(ofNoteText: noteText), !yaml.allSatisfy(\.isWhitespace) else { return nil }
        // The YAML starts on the note's second line.
        let start = lines.place(line: 2, column: 1)
        guard !YAMLNesting.exceedsSafeDepth(yaml), !YAMLAliasExpansion.exceedsAnchorCount(yaml) else { return (.tooComplex, start) }
        do {
            // YAML that holds only comments has no document, and no properties.
            guard let root = try BoundedYAML.composed(yaml) else { return nil }
            guard !YAMLAliasExpansion.exceedsLimits(root, sourceByteCount: yaml.utf8.count) else { return (.tooComplex, start) }
            return root.mapping == nil && !isNull(root) ? (.notAMapping, start) : nil
        } catch {
            let (reason, mark) = Self.reason(of: error)
            return (.invalidYAML(reason: reason), mark.map { mark in lines.place(line: mark.line + 1, column: mark.column) } ?? start)
        }
    }

    /// The names Obsidian itself gives a type. `.obsidian/types.json` usually repeats them, and does not have to.
    private static let builtInTypeKeys = ["aliases", "cssclasses", "tags"]

    /// The properties whose written value Obsidian does not accept for the type `.obsidian/types.json`, or Obsidian itself,
    /// gives them, with the place of the property's name.
    public static func typeMismatches(inNoteText noteText: String, declaredTypes: [String: PropertyType],
                                      lines: TextLines) -> [(key: String, declaredType: PropertyType, place: TextPlace?)] {
        guard let yaml = yaml(ofNoteText: noteText), let entries = BaseFrontmatter.entries(fromYAML: yaml) else { return [] }
        let builtInTypes = builtInTypeKeys.compactMap { key in NoteProperties.defaultType(forKey: key).map { type in (key, type) } }
        let typesByFoldedKey = Dictionary(declaredTypes.map { key, type in (key.lowercased(), type) } + builtInTypes,
                                          uniquingKeysWith: { firstType, _ in firstType })
        let mismatches = entries.compactMap { entry -> (key: String, declaredType: PropertyType)? in
            guard let type = typesByFoldedKey[entry.key.lowercased()], !PropertyTypeRule.accepts(entry.node, as: type) else { return nil }
            return (entry.key, type)
        }
        guard !mismatches.isEmpty else { return [] }
        let linesByKey = keyLines(inYAML: yaml)
        return mismatches.map { mismatch in
            (mismatch.key, mismatch.declaredType, linesByKey[mismatch.key].map { line in lines.place(line: line + 1, column: 1) })
        }
    }

    /// The text between the frontmatter's first and last line; nil for a note without one.
    private static func yaml(ofNoteText noteText: String) -> String? {
        let source = noteText as NSString
        let length = FrontmatterLocator.length(in: source)
        guard length > 0 else { return nil }
        let block = source.substring(to: length) as NSString
        let yamlStart = NSMaxRange(block.lineRange(for: NSRange(location: 0, length: 0)))
        let yamlEnd = block.lineRange(for: NSRange(location: length - 1, length: 0)).location
        return yamlEnd > yamlStart ? block.substring(with: NSRange(location: yamlStart, length: yamlEnd - yamlStart)) : ""
    }

    /// The line of the YAML, from 1, each key of its mapping is on.
    private static func keyLines(inYAML yaml: String) -> [String: Int] {
        guard let root = try? BoundedYAML.composed(yaml), let mapping = root.mapping else { return [:] } // Read before: only its lines are missing.
        return mapping.reduce(into: [:]) { linesByKey, entry in
            if let key = entry.key.string, let mark = entry.key.mark { linesByKey[key] = mark.line }
        }
    }

    private static func isNull(_ node: Node) -> Bool {
        guard case .scalar(let scalar) = node else { return false }
        return NoteProperties.value(ofScalarText: scalar.string, isPlain: scalar.style == .plain, declaredType: nil) == .empty
    }

    private static func reason(of error: any Error) -> (reason: String, mark: Mark?) {
        guard let yamlError = error as? YamlError else { return (String(describing: error), nil) }
        switch yamlError {
        case .scanner(_, let problem, let mark, _), .parser(_, let problem, let mark, _), .composer(_, let problem, let mark, _):
            return (problem, mark)
        case .duplicatedKeysInMapping(let duplicates, let context):
            return ("written more than once: " + duplicates.sorted().joined(separator: ", "), context.mark)
        default:
            return (yamlError.description, nil)
        }
    }
}
