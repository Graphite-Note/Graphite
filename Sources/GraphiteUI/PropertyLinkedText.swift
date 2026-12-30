/**
 * File: PropertyLinkedText.swift
 * ------------------------------
 * Layer: UI
 * Description: A property's text with the links written in it drawn as links that open: web addresses, Markdown links
 *              and Wikilinks inside other text, as Obsidian's Properties shows them.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// The links of a property's text and how each reads (a Wikilink's alias, a Markdown link's words, an address as written).
struct PropertyTextLinks: Equatable {
    struct Link: Equatable {
        let link: LinkInText
        let label: String
        /// In UTF-16 code units of the text.
        let range: NSRange
    }

    let text: String
    let links: [Link]

    init(_ text: String) {
        self.text = text
        let source = text as NSString
        links = LinkLocator.links(in: text).map { located in
            Link(link: located.link, label: Self.label(of: source.substring(with: located.range)), range: located.range)
        }
    }

    /// Whether a text holds a link a property should draw as one.
    static func containsLink(_ text: String) -> Bool {
        text.contains("[") || text.contains("://") || text.localizedCaseInsensitiveContains("www.") ? !LinkLocator.links(in: text).isEmpty : false
    }

    /// `[[Note|words]]` reads as its words, `[[Note]]` as its name, `[words](address)` as its words, an address as written.
    static func label(of written: String) -> String {
        if written.hasPrefix("[["), written.hasSuffix("]]") {
            let parts = written.dropFirst(2).dropLast(2).split(separator: "|", maxSplits: 1).map(String.init)
            return parts.last ?? written
        }
        if written.hasPrefix("["), let closing = written.range(of: "](") {
            let words = String(written[written.index(after: written.startIndex)..<closing.lowerBound])
            return words.isEmpty ? String(written[closing.upperBound...].dropLast()) : words
        }
        return written
    }

    /// The text with each link underlined and marked to open (`PropertyLinkOpening`), the rest as written.
    var attributed: AttributedString {
        let source = text as NSString
        var result = AttributedString()
        var position = 0
        for (linkIndex, link) in links.enumerated() {
            if link.range.location > position {
                result += AttributedString(source.substring(with: NSRange(location: position, length: link.range.location - position)))
            }
            var linkText = AttributedString(link.label)
            linkText.link = PropertyLinkOpening.address(ofLinkAt: linkIndex)
            linkText.underlineStyle = .single
            result += linkText
            position = NSMaxRange(link.range)
        }
        if position < source.length { result += AttributedString(source.substring(from: position)) }
        return result
    }
}

/// The addresses a property's drawn links carry, which the view turns back into its links when one is opened.
enum PropertyLinkOpening {
    static let scheme = "graphite-property-link"

    static func address(ofLinkAt linkIndex: Int) -> URL { URL(string: "\(scheme):\(linkIndex)")! }

    static func linkIndex(of address: URL) -> Int? {
        guard address.scheme == scheme else { return nil }
        return Int(address.absoluteString.dropFirst(scheme.count + 1))
    }
}

/// A property's text whose links open: a click on one on the Mac. On the iPhone and the iPad a tap opens the link when it
/// is the text's only one and the value is not editable, and otherwise a menu that opens each link or edits the text.
struct PropertyLinkedText: View {
    let text: String
    /// Follows a note link: its target, and whether it is a Wikilink.
    let follow: ((String, Bool) -> Void)?
    /// The menu's Edit Text on the iPhone and the iPad; nil on the Mac, where the row's menu edits, and where the value
    /// cannot be changed.
    var editText: (() -> Void)? = nil
    @Environment(\.openURL) private var openURL

    var body: some View {
        let links = PropertyTextLinks(text)
        let drawn = Text(links.attributed).multilineTextAlignment(.leading)
            .environment(\.openURL, OpenURLAction { address in
                guard let linkIndex = PropertyLinkOpening.linkIndex(of: address) else { return .systemAction }
                if links.links.indices.contains(linkIndex) { open(links.links[linkIndex].link) }
                return .handled
            })
        #if canImport(UIKit)
        if editText == nil, links.links.count == 1, let onlyLink = links.links.first {
            Button { open(onlyLink.link) } label: { drawn }.buttonStyle(.plain)
        } else {
            Menu {
                ForEach(Array(links.links.enumerated()), id: \.offset) { _, link in
                    Button("Open \u{201C}\(link.label)\u{201D}", systemImage: "arrow.up.forward.square") { open(link.link) }
                }
                if let editText { Button("Edit Text", systemImage: "character.cursor.ibeam", action: editText) }
            } label: { drawn }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityHint(editText == nil ? "Opens a link" : "Opens a link or edits the text")
        }
        #else
        drawn
        #endif
    }

    private func open(_ link: LinkInText) {
        switch link {
        case .web(let location): openURL.followLink(location)
        case .note(let target, let isWiki): follow?(target, isWiki)
        }
    }
}
