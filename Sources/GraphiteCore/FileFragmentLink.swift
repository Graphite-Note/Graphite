/**
 * File: FileFragmentLink.swift
 * ----------------------------
 * Layer: Core
 * Description: A link to a place in a file that is not a note: a page of a PDF, a time in a recording.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// The text of a link to a place in a file: `[[Paper.pdf#page=3|Paper, p.3]]` or `[[Lecture.m4a#t=83|1:23]]`, and the Markdown
/// form of the same link in a vault that writes Markdown links.
enum FileFragmentLink {
    /// - Parameters:
    ///   - linkTarget: The file as the vault's link format names it (see `LinkCompletion.linkTarget`).
    ///   - fragment: What follows the `#`.
    ///   - usesWikilinks: The vault's setting. A name no Wikilink can hold gets a Markdown link whatever it says.
    static func text(linkTarget: String, fragment: String, label: String, usesWikilinks: Bool) -> String {
        if usesWikilinks, LinkRewriter.canBeWrittenInWikilink(linkTarget) { return "[[\(linkTarget)#\(fragment)|\(label)]]" }
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~/")
        let destination = linkTarget.addingPercentEncoding(withAllowedCharacters: unreserved) ?? linkTarget
        return "[\(escapedLabel(label))](\(destination)#\(fragment))"
    }

    private static func escapedLabel(_ label: String) -> String {
        label.replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
    }
}
