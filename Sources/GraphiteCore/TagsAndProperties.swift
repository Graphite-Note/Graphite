import Foundation
import Yams

/// How the Tags and Properties views order their lists, as in Obsidian.
public enum VaultListSortOrder: String, CaseIterable, Identifiable, Sendable {
    case nameAscending, nameDescending, frequencyDescending, frequencyAscending

    public var id: String { rawValue }

    /// `items` in this order; equal counts fall back to the name, so the list never shuffles.
    public func sorted<Item>(_ items: [Item], name: (Item) -> String, count: (Item) -> Int) -> [Item] {
        let namedItems = NaturalNameOrder.sorted(items, isDescending: self == .nameDescending, name: name)
        guard self == .frequencyDescending || self == .frequencyAscending else { return namedItems }
        // By count, then by place in the order of names.
        return namedItems.enumerated().map { place, item in (item: item, place: place, count: count(item)) }.sorted { first, second in
            if first.count != second.count { return self == .frequencyDescending ? first.count > second.count : first.count < second.count }
            return first.place < second.place
        }.map { countedItem in countedItem.item }
    }
}

/// A tag in the Tags view, with the tags nested under it.
public struct TagTreeNode: Identifiable, Equatable, Sendable {
    /// The whole tag, such as `course/math`.
    public let tag: String
    /// The part after the last slash, such as `math`.
    public let name: String
    /// Notes with this tag or a tag nested under it.
    public let fileCount: Int
    public let children: [TagTreeNode]
    public var id: String { tag.lowercased() }
}

/// One row of the nested Tags view: a tag, how deep it is nested, and whether tags are nested
/// under it.
public struct TagTreeVisibleRow: Identifiable, Equatable, Sendable {
    /// The whole tag, such as `course/math`.
    public let tag: String
    /// The part after the last slash, such as `math`.
    public let name: String
    /// Notes with this tag or a tag nested under it.
    public let fileCount: Int
    /// 0 for a tag at the top, 1 for one nested in it, and so on.
    public let depth: Int
    public let hasNestedTags: Bool
    /// The `id` of the tag's `TagTreeNode`, which the expanded tags are kept by.
    public var id: String { tag.lowercased() }
}

public enum TagTree {
    /// Nests `course/math` under `course`, as Obsidian's Tags view does with nested tags
    /// shown. `counts` should hold every level, each counting the notes with that tag or
    /// one below it; a level missing from it is added with the largest count below it.
    public static func nodes(from counts: [(tag: String, fileCount: Int)], sortedBy order: VaultListSortOrder) -> [TagTreeNode] {
        var countByKey: [String: (tag: String, fileCount: Int)] = [:]
        for entry in counts where !entry.tag.isEmpty {
            let key = entry.tag.lowercased()
            countByKey[key] = (entry.tag, max(countByKey[key]?.fileCount ?? 0, entry.fileCount))
        }
        for entry in Array(countByKey.values) {
            var ancestor = parent(of: entry.tag)
            while let ancestorTag = ancestor {
                let key = ancestorTag.lowercased()
                countByKey[key] = (countByKey[key]?.tag ?? ancestorTag, max(countByKey[key]?.fileCount ?? 0, entry.fileCount))
                ancestor = parent(of: ancestorTag)
            }
        }
        var childrenByParentKey: [String: [(tag: String, fileCount: Int)]] = [:]
        for entry in countByKey.values {
            childrenByParentKey[parent(of: entry.tag)?.lowercased() ?? "", default: []].append(entry)
        }
        func nodes(under parentKey: String) -> [TagTreeNode] {
            let children = (childrenByParentKey[parentKey] ?? []).map { entry in
                TagTreeNode(tag: entry.tag, name: name(of: entry.tag), fileCount: entry.fileCount, children: nodes(under: entry.tag.lowercased()))
            }
            return order.sorted(children, name: \.name, count: \.fileCount)
        }
        return nodes(under: "")
    }

    /// The rows of the nested Tags view, top to bottom: each top tag, and under an expanded tag
    /// the tags nested in it, one level deeper. The view draws them as one flat list with an
    /// indent per level: SwiftUI's outline list on the Mac looks up each row of a disclosure
    /// group by walking the rows before it, which froze the main thread for about 4 s when the
    /// Tags view of a vault with 3,000 tags appeared (measured 2026-11-10).
    /// - Parameter expandedTags: The `id`s of the tags whose nested tags are shown.
    public static func visibleRows(of nodes: [TagTreeNode], expandedTags: Set<String>) -> [TagTreeVisibleRow] {
        var rows: [TagTreeVisibleRow] = []
        func appendRows(of levelNodes: [TagTreeNode], depth: Int) {
            for node in levelNodes {
                rows.append(TagTreeVisibleRow(tag: node.tag, name: node.name, fileCount: node.fileCount, depth: depth,
                                              hasNestedTags: !node.children.isEmpty))
                if !node.children.isEmpty, expandedTags.contains(node.id) { appendRows(of: node.children, depth: depth + 1) }
            }
        }
        appendRows(of: nodes, depth: 0)
        return rows
    }

    /// `course` for `course/math`; nil for a tag at the top.
    static func parent(of tag: String) -> String? {
        guard let slash = tag.range(of: "/", options: .backwards), slash.lowerBound > tag.startIndex else { return nil }
        return String(tag[..<slash.lowerBound])
    }

    static func name(of tag: String) -> String {
        guard let slash = tag.range(of: "/", options: .backwards) else { return tag }
        let name = String(tag[slash.upperBound...])
        return name.isEmpty ? tag : name
    }
}

/// Renames a property in one note, as Obsidian's Properties view does across the vault.
public enum PropertyRenaming {
    /// The edit that renames `key` (matched ignoring case, as Obsidian matches property
    /// names) to `newKey` where the name is written, changing nothing else, or nil when the
    /// note has no such property. Throws when the note already has a property named
    /// `newKey`, or when its properties cannot be read or would read differently afterwards.
    /// - Parameter selection: The cursor in the note, kept on the same text.
    public static func edit(renaming key: String, to newKey: String, in noteText: String, selection: NSRange = NSRange(location: 0, length: 0)) throws -> MarkdownTextEdit? {
        let newName = newKey.trimmingCharacters(in: .whitespaces)
        guard !newName.isEmpty else { throw GraphiteError.invalidFile("A property needs a name.") }
        let source = noteText as NSString
        let frontmatterLength = FrontmatterLocator.length(in: source)
        guard frontmatterLength > 0, let yaml = BasePropertyEditing.frontmatterYAML(in: noteText) else { return nil }
        guard let properties = NoteProperties.parse(yaml) else {
            throw GraphiteError.invalidFile("This note's properties are not valid YAML, so Graphite leaves them unchanged.")
        }
        guard let property = properties.first(where: { property in property.key == key })
                ?? properties.first(where: { property in property.key.caseInsensitiveCompare(key) == .orderedSame }) else { return nil }
        guard property.key != newName else { return nil }
        if properties.contains(where: { other in other.key != property.key && other.key.caseInsensitiveCompare(newName) == .orderedSame }) {
            throw GraphiteError.unavailable("This note already has a property named “\(newName)”.")
        }
        guard let keyRange = rangeOfKey(property.key, in: source, frontmatterLength: frontmatterLength) else {
            throw GraphiteError.invalidFile("Graphite could not find where “\(property.key)” is written in this note.")
        }
        let replacement = NoteProperties.quotedIfNeeded(newName)
        let renamedText = source.replacingCharacters(in: keyRange, with: replacement)
        // Only the name may change: every value, and the order, must read the same.
        // Read as they are written, as a name can have a type of its own: `topic: physics` is text, `tags: physics` a list.
        let renamedEntries = BasePropertyEditing.frontmatterYAML(in: renamedText).flatMap(BaseFrontmatter.entries)
        let expectedEntries = BaseFrontmatter.entries(fromYAML: yaml)?.map { original in
            original.key == property.key ? BaseFrontmatterEntry(key: newName, node: original.node) : original
        }
        guard let renamedEntries, renamedEntries == expectedEntries else {
            throw GraphiteError.invalidFile("Renaming “\(property.key)” here would change other properties, so this note is left unchanged.")
        }
        let lengthChange = (replacement as NSString).length - keyRange.length
        var selectionAfter = selection
        if selection.location >= NSMaxRange(keyRange) { selectionAfter.location += lengthChange }
        else if NSMaxRange(selection) > keyRange.location { selectionAfter = NSRange(location: keyRange.location + (replacement as NSString).length, length: 0) }
        return MarkdownTextEdit(range: keyRange, replacement: replacement, selectionAfter: selectionAfter)
    }

    /// Whether a note has the property, however its capitals are written. Properties that cannot be read have none.
    public static func hasProperty(_ key: String, in noteText: String) -> Bool {
        guard let yaml = BasePropertyEditing.frontmatterYAML(in: noteText), let properties = NoteProperties.parse(yaml) else { return false }
        return properties.contains { property in property.key.caseInsensitiveCompare(key) == .orderedSame }
    }

    /// A top-level mapping key written plainly or in quotes, up to the colon that ends it.
    private static let keyLinePattern = PropertyRenamingPattern.keyLinePattern.compiled()

    private static func rangeOfKey(_ key: String, in source: NSString, frontmatterLength: Int) -> NSRange? {
        // The first line is the opening `---`.
        var location = NSMaxRange(source.lineRange(for: NSRange(location: 0, length: 0)))
        while location < frontmatterLength {
            var lineEnd = 0, contentsEnd = 0
            source.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            let line = source.substring(with: NSRange(location: location, length: contentsEnd - location))
            if let writtenRange = writtenKeyRange(of: key, inLine: line) {
                return NSRange(location: location + writtenRange.location, length: writtenRange.length)
            }
            location = lineEnd
        }
        return nil
    }

    /// Where `key` is written at the start of `line`, its quotes included, when the line is that property's.
    static func writtenKeyRange(of key: String, inLine line: String) -> NSRange? {
        guard let match = keyLinePattern.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)),
              decodedKey((line as NSString).substring(with: match.range(at: 1))) == key else { return nil }
        return match.range(at: 1)
    }

    /// The key a YAML parser reads from `keyText`, quotes and escapes resolved.
    private static func decodedKey(_ keyText: String) -> String? {
        (try? BoundedYAML.composed(keyText + ": 0"))?.mapping?.first?.key.string
    }
}

/// The constant patterns of `PropertyRenaming`; `StaticPatternTests` compiles every case.
enum PropertyRenamingPattern: String, StaticPatternSet {
    case keyLinePattern = #"^("(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|[^\s#"'\-?:][^\r\n]*?|-[^\s][^\r\n]*?)[ \t]*:(?=[ \t]|$)"#
}
