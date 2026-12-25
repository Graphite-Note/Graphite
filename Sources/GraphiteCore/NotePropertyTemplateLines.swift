/**
 * File: NotePropertyTemplateLines.swift
 * -------------------------------------
 * Layer: Core
 * Description: A template's properties in a note that has properties of its own, on the lines the template writes them on:
 *              with their comments, quotes and digits (`phone: 0262033844`).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Foundation

enum NotePropertyTemplateLines {
    /// `frontmatter`, a note's with a template's properties written into it anew, with the lines of `templateFrontmatter`
    /// for those the note did not have or had without a value. As it is where the lines put together would read otherwise,
    /// such as `*a` without its anchor. Both hold their delimiter lines.
    static func frontmatter(_ frontmatter: String, withLinesOf templateFrontmatter: String, notInNote noteProperties: [NoteProperty]) -> String {
        guard let template = PropertyLines(of: templateFrontmatter), let written = PropertyLines(of: frontmatter) else { return frontmatter }
        var lines = written.lines
        var takenValues: [String: PropertyValue] = [:]
        // From the last to the first, so the lines before stay where they are.
        for (position, property) in written.properties.enumerated().reversed() {
            guard let templatePosition = TemplateInsertion.index(of: property.key, in: template.properties) else { continue }
            let noteProperty = TemplateInsertion.index(of: property.key, in: noteProperties).map { index in noteProperties[index] }
            guard noteProperty == nil || noteProperty?.value == .empty else { continue }
            let writtenLines = written.valueLines[position], templateLines = template.valueLines[templatePosition]
            // A line with a comment of the note's own stays.
            guard written.lines[writtenLines].map(NotePropertyYAMLLines.content) == NoteProperties.serializedLines(of: property),
                  var firstLine = template.lines[templateLines].first else { continue }
            let templateKey = template.properties[templatePosition].key
            if templateKey != property.key {
                guard let keyRange = PropertyRenaming.writtenKeyRange(of: templateKey, inLine: NotePropertyYAMLLines.content(firstLine)) else { continue }
                firstLine = (firstLine as NSString).replacingCharacters(in: keyRange, with: NoteProperties.quotedIfNeeded(property.key))
            }
            // The comments above a property the note did not have come with it.
            let commentsStart = templatePosition == 0 ? 0 : template.valueLines[templatePosition - 1].upperBound
            let comments = noteProperty == nil ? template.lines[commentsStart..<templateLines.lowerBound] : []
            lines.replaceSubrange(writtenLines, with: comments + [firstLine] + template.lines[templateLines].dropFirst())
            takenValues[property.key] = template.properties[templatePosition].value
        }
        let result = written.frontmatter.replacingCharacters(in: written.region.yamlRange, with: lines.joined())
        guard !takenValues.isEmpty, let resultProperties = PropertyLines(of: result)?.properties, resultProperties.count == written.properties.count,
              zip(resultProperties, written.properties).allSatisfy({ property, writtenProperty in
                  property.key == writtenProperty.key && NoteProperties.isSameValue(property.value, takenValues[property.key] ?? writtenProperty.value)
              }) else { return frontmatter }
        return result
    }

    /// The properties of a frontmatter with the lines each is written on; nil where the lines cannot be told apart, as in `{a: 1}`.
    private struct PropertyLines {
        let frontmatter: NSString
        let region: FrontmatterRegion
        let lines: [String]
        let properties: [NoteProperty]
        /// Without the comments and empty lines below each value.
        let valueLines: [Range<Int>]

        init?(of frontmatter: String) {
            self.frontmatter = frontmatter as NSString
            guard let region = FrontmatterRegion(in: self.frontmatter) else { return nil }
            self.region = region
            let yaml = self.frontmatter.substring(with: region.yamlRange)
            let lines = NotePropertyYAMLLines.lines(of: yaml)
            guard let entries = NoteProperties.mappingEntries(ofYAML: yaml), let starts = NoteProperties.startLineIndices(of: entries, in: lines),
                  let properties = NoteProperties.parse(yaml), properties.count == entries.count else { return nil }
            self.lines = lines
            self.properties = properties
            valueLines = entries.indices.map { position in
                let end = position + 1 < starts.count ? starts[position + 1] : lines.count
                return starts[position]..<NoteProperties.valueLinesEnd(of: starts[position]..<end, in: lines, entry: entries[position])
            }
        }
    }
}
