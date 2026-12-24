/**
 * File: ReadingCopiedLinks.swift
 * ------------------------------
 * Layer: UI
 * Description: What text copied or shared from the reading view, and from Live Preview's rendered blocks, writes for its links.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 21/12/2026
 */

import Foundation

/// What a copy of text writes for one link in it; the reading view hands it to Textual, which makes the copy.
enum ReadingCopiedLink: Equatable {
    /// The link's text, linked to this address.
    case address(URL)
    /// The link's text; only an app that reads the note's name in the HTML makes a link of it.
    case note(target: String)
    /// The link's text, picture or formula, linked to nothing.
    case unlinked
    /// Another text than the one shown, linked to nothing.
    case text(String)
}

extension GraphiteOpenLink {
    /// The copy of a link of the reading view. Only Graphite follows its own addresses, so none of them reaches the
    /// pasteboard: another app got a dead link, and a note `[Lecture](graphite://open?target=Lecture)`.
    /// - A Wikilink names its note, which a paste into a note writes as a Wikilink again (`HTMLToMarkdown`).
    /// - A Markdown link to a file has the path it was written with.
    /// - A footnote's number is in brackets, as Obsidian copies it: bare, it ran into the word before it.
    /// - A tag and a picture are themselves.
    static func copiedLink(for location: URL) -> ReadingCopiedLink {
        guard location.scheme == scheme else { return .address(location) }
        if let linkNumber = footnoteNumber(of: location) { return .text("[\(RenderedFootnote.number(ofLinkNumber: linkNumber))]") }
        guard let link = target(of: location) else { return .unlinked }
        guard !link.isWiki else { return .note(target: link.target) }
        // The path is percent-encoded and the heading after it is not (`LinkLocator.markdownLinkTarget`).
        let parts = link.target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let fragment = parts.dropFirst().first?.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).map { encoded in "#" + encoded }
        return URL(string: parts[0] + (fragment ?? "")).map(ReadingCopiedLink.address) ?? .unlinked
    }
}
