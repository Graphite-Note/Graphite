/**
 * File: ReadingUnreadableProperties.swift
 * ---------------------------------------
 * Layer: UI
 * Description: The reading view's line in place of the Properties panel when the note's frontmatter is not valid YAML,
 *              as Live Preview says it, instead of the panel disappearing without a word.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

enum ReadingUnreadableProperties {
    /// The block's number: below every block the note's body makes, which count up from zero.
    static let blockIdentifier = -1
    static let message = "**⚠︎ Properties not shown.** They are not valid YAML. Open the note in Source mode to fix them."

    /// The line for a frontmatter whose YAML does not parse; nil for none, for an empty one and for readable YAML.
    static func block(inFrontmatter frontmatter: String) -> RenderedBlock? {
        guard isUnreadable(frontmatter: frontmatter) else { return nil }
        return .markdown(id: blockIdentifier, text: message)
    }

    static func isUnreadable(frontmatter: String) -> Bool {
        guard !frontmatter.isEmpty, let yaml = try? MarkdownSemantics.parse(frontmatter).frontmatter else { return false } // None: nothing to say.
        guard !yaml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return NoteProperties.parse(yaml) == nil
    }
}
