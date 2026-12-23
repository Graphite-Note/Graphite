/**
 * File: WebLinkPreview.swift
 * --------------------------
 * Layer: Core
 * Description: YouTube addresses a note embeds as a video card, the title and thumbnail read from a page or from oEmbed,
 *              and the edits that title a bare web address or make it a preview.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation

/// A YouTube video or playlist, which `![title](address)` on a line of its own shows as a
/// card, as Obsidian embeds it.
public struct WebVideo: Equatable, Hashable, Sendable {
    public enum Content: Equatable, Hashable, Sendable {
        case video(identifier: String)
        case playlist(identifier: String)
    }

    public let content: Content
    /// The address as written, which a tap on the card opens.
    public let address: URL

    private static let identifierCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
    private static let youTubeHosts: Set<String> = ["youtube.com", "m.youtube.com", "music.youtube.com", "youtube-nocookie.com"]

    /// Nil for an address that is not a YouTube video or playlist.
    public init?(address: URL) {
        guard let scheme = address.scheme?.lowercased(), scheme == "https" || scheme == "http",
              var host = address.host?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let pathParts = address.path.split(separator: "/").map(String.init)
        let query = URLComponents(url: address, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func queryValue(_ name: String) -> String? { query.first { item in item.name == name }?.value.flatMap(Self.validIdentifier) }
        if host == "youtu.be", let identifier = pathParts.first.flatMap(Self.validIdentifier) {
            content = .video(identifier: identifier)
        } else if Self.youTubeHosts.contains(host) {
            if pathParts.first == "watch", let identifier = queryValue("v") {
                content = .video(identifier: identifier)
            } else if pathParts.count >= 2, ["shorts", "embed", "live", "v"].contains(pathParts[0]),
                      let identifier = Self.validIdentifier(pathParts[1]) {
                content = .video(identifier: identifier)
            } else if pathParts.first == "playlist", let identifier = queryValue("list") {
                content = .playlist(identifier: identifier)
            } else {
                return nil
            }
        } else {
            return nil
        }
        self.address = address
    }

    /// The video of a Markdown embed (`![title](address)`) written alone on its line; never
    /// one of a wikilink embed, which names a vault file.
    public init?(embed: EmbedReference) {
        guard !embed.isWiki else { return nil }
        let destination = embed.target.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? embed.target
        guard let address = URL(string: destination) else { return nil }
        self.init(address: address)
    }

    public var isPlaylist: Bool {
        if case .playlist = content { return true }
        return false
    }

    /// The thumbnail YouTube serves for a video at a fixed address; a playlist's is known only
    /// from oEmbed.
    public var directThumbnail: URL? {
        guard case .video(let identifier) = content else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(identifier)/hqdefault.jpg")
    }

    /// YouTube's oEmbed answer for the address: its title and thumbnail, for videos and
    /// playlists alike.
    public var oEmbedRequest: URL? {
        var components = URLComponents(string: "https://www.youtube.com/oembed")
        components?.queryItems = [URLQueryItem(name: "url", value: address.absoluteString), URLQueryItem(name: "format", value: "json")]
        return components?.url
    }

    private static func validIdentifier(_ candidate: String) -> String? {
        guard candidate.count >= 6, candidate.count <= 64, candidate.unicodeScalars.allSatisfy(identifierCharacters.contains) else { return nil }
        return candidate
    }
}

/// What a page says of itself: its title, and a picture for a card.
public struct WebLinkDetails: Equatable, Sendable {
    public let title: String?
    public let thumbnail: URL?

    public init(title: String?, thumbnail: URL?) {
        self.title = title
        self.thumbnail = thumbnail
    }

    /// The most of a page read for its title: the `<head>` comes first, and a page larger than
    /// this is not read to its end.
    public static let maximumPageBytes = 512 * 1024
    private static let ogTitlePattern = WebLinkDetailsPattern.ogTitle.compiled()
    private static let ogTitleAfterContentPattern = WebLinkDetailsPattern.ogTitleAfterContent.compiled()
    private static let titlePattern = WebLinkDetailsPattern.title.compiled()
    private static let statedCharacterSetPattern = WebLinkDetailsPattern.statedCharacterSet.compiled()

    /// Reads an oEmbed answer (`{"title": …, "thumbnail_url": …}`); nil when it is not one.
    public static func fromOEmbed(_ data: Data) -> WebLinkDetails? {
        guard let answer = try? JSONDecoder().decode(OEmbedAnswer.self, from: data) else { return nil } // Not oEmbed's JSON ("Not Found"): no details.
        let title = answer.title.map(cleanedTitle).flatMap { title in title.isEmpty ? nil : title }
        let thumbnail = answer.thumbnail_url.flatMap(URL.init(string:))
        guard title != nil || thumbnail != nil else { return nil }
        return WebLinkDetails(title: title, thumbnail: thumbnail)
    }

    /// The fields of an oEmbed answer that a card shows, named as oEmbed names them.
    private struct OEmbedAnswer: Decodable {
        let title: String?
        let thumbnail_url: String?
    }

    /// The details of a page as it was sent. An older page is written in the character set its answer or its own `<meta>`
    /// names: read as UTF-8, `é` became `\u{FFFD}` in the title written into the note.
    /// - Parameter textEncodingName: The character set the answer's header names, if any; it counts before the page's own.
    public static func fromPage(_ page: Data, textEncodingName: String?) -> WebLinkDetails? {
        fromHTML(text(ofPage: page, textEncodingName: textEncodingName))
    }

    private static func text(ofPage page: Data, textEncodingName: String?) -> String {
        let beginning = String(decoding: page.prefix(maximumBytesBeforeCharacterSet), as: UTF8.self)
        let match = statedCharacterSetPattern.firstMatch(in: beginning, range: NSRange(location: 0, length: (beginning as NSString).length))
        let encodingName = textEncodingName ?? match.map { match in (beginning as NSString).substring(with: match.range(at: 1)) }
        // A page that names none is UTF-8 when it reads as such, and Windows' Western set otherwise, as in a browser.
        let encoding = encodingName.flatMap(encoding(named:)) ?? (decoded(page, as: .utf8) == nil ? .windowsCP1252 : .utf8)
        return decoded(page, as: encoding) ?? String(decoding: page, as: UTF8.self)
    }

    /// Where a page's `<meta>` states its character set, near its start.
    private static let maximumBytesBeforeCharacterSet = 4_096

    /// Reading stops at `maximumPageBytes`, which can cut the last character: up to three bytes are left out.
    private static func decoded(_ page: Data, as encoding: String.Encoding) -> String? {
        (0...3).lazy.compactMap { cutByteCount in String(data: page.dropLast(cutByteCount), encoding: encoding) }.first
    }

    /// Nil for a name the system does not know. As in browsers, a page of Latin-1 is read as Windows' set, which holds the
    /// typographic quotes and dashes such pages use, and one of GB 2312 as GB 18030, which holds it.
    private static func encoding(named name: String) -> String.Encoding? {
        let systemEncoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        guard systemEncoding != kCFStringEncodingInvalidId else { return nil }
        if ["gb2312", "gbk"].contains(name.lowercased()) {
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        }
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(systemEncoding))
        return encoding == .isoLatin1 || encoding == .ascii ? .windowsCP1252 : encoding
    }

    /// The page's `og:title`, or else its `<title>`, with HTML's character references read.
    public static func fromHTML(_ html: String) -> WebLinkDetails? {
        let text = html as NSString
        let wholeText = NSRange(location: 0, length: text.length)
        let match = ogTitlePattern.firstMatch(in: html, range: wholeText) ?? ogTitleAfterContentPattern.firstMatch(in: html, range: wholeText)
            ?? titlePattern.firstMatch(in: html, range: wholeText)
        guard let match, match.range(at: 1).location != NSNotFound else { return nil }
        let title = cleanedTitle(HTMLToMarkdown.readingCharacterReferences(in: text.substring(with: match.range(at: 1))))
        return title.isEmpty ? nil : WebLinkDetails(title: title, thumbnail: nil)
    }

    /// One line, spaces collapsed.
    private static func cleanedTitle(_ title: String) -> String {
        title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// The edits of a bare web address's menu: Use Page Title and Show Preview.
public enum WebLinkEditing {
    private static let listMarkerPrefixPattern = WebLinkDetailsPattern.listMarkerPrefix.compiled()

    /// The bare address at a character of the note, as the editor styles it: not one in code,
    /// math, a link or an embed. Its range is in the whole text.
    public static func bareAddress(at location: Int, in text: NSString) -> BareWebAddress? {
        guard location >= 0, location <= text.length, text.length > 0 else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: min(location, text.length - 1), length: 0))
        let spans = MarkdownStyleScanner.spans(in: text, range: lineRange)
        // A bare address is a link span that is its whole element: a link's label has brackets around it.
        guard let span = spans.first(where: { span in
            span.style == .link && span.inlineElementRange == span.range && (NSLocationInRange(location, span.range) || location == NSMaxRange(span.range))
        }) else { return nil }
        return WebAddressSyntax.addresses(in: text, range: span.range).first { address in address.range == span.range }
    }

    /// `[title](address)` in place of the bare address, the cursor after it.
    public static func titledLink(_ address: BareWebAddress, title: String, in text: NSString) -> MarkdownTextEdit? {
        guard isUnchanged(address, in: text) else { return nil }
        let replacement = "[\(escapedLabel(title))](\(destination(of: address, in: text)))"
        return MarkdownTextEdit(range: address.range, replacement: replacement,
                                selectionAfter: NSRange(location: address.range.location + (replacement as NSString).length, length: 0))
    }

    /// Whether the address's menu offers Show Preview: YouTube has one, except in a row of a table, which a line of
    /// its own would cut in two.
    public static func offersPreview(of address: BareWebAddress, in text: NSString) -> Bool {
        WebVideo(address: address.location) != nil && !isInTableRow(address, in: text)
    }

    /// `![title](address)` in place of the bare address, on a line of its own so it is drawn as
    /// a card: line breaks go before and after it where the line has other text. In a quote or a
    /// callout the new lines start with its `>` markers, so it stays one quote.
    public static func preview(_ address: BareWebAddress, title: String, in text: NSString) -> MarkdownTextEdit? {
        guard isUnchanged(address, in: text), !isInTableRow(address, in: text) else { return nil }
        let lineRange = text.lineRange(for: address.range)
        let (quoteMarkers, before) = quoteMarkersAndText(before: address, in: text)
        let lineContentEnd = lineRange.location + lineContentLength(of: text.substring(with: lineRange) as NSString)
        let after = text.substring(with: NSRange(location: NSMaxRange(address.range), length: max(0, lineContentEnd - NSMaxRange(address.range))))
        let isAloneBefore = listMarkerPrefixPattern.firstMatch(in: before, range: NSRange(location: 0, length: (before as NSString).length)) != nil
        let isAloneAfter = after.allSatisfy(\.isWhitespace)
        let embed = "![\(escapedLabel(title))](\(destination(of: address, in: text)))"
        let lineBreak = "\n" + quoteMarkers
        let replacement = (isAloneBefore ? "" : lineBreak) + embed + (isAloneAfter ? "" : lineBreak)
        let embedEnd = address.range.location + (isAloneBefore ? 0 : (lineBreak as NSString).length) + (embed as NSString).length
        return MarkdownTextEdit(range: address.range, replacement: replacement, selectionAfter: NSRange(location: embedEnd, length: 0))
    }

    /// The `>` markers the address's line starts with, as written, and the text between them and the address.
    private static func quoteMarkersAndText(before address: BareWebAddress, in text: NSString) -> (quoteMarkers: String, text: String) {
        let lineStart = text.lineRange(for: address.range).location
        let beforeAddress = text.substring(with: NSRange(location: lineStart, length: address.range.location - lineStart))
        let content = MarkdownQuoteSyntax.markersRemoved(from: beforeAddress).content
        return (String(beforeAddress.dropLast(content.count)), content)
    }

    private static func isInTableRow(_ address: BareWebAddress, in text: NSString) -> Bool {
        if quoteMarkersAndText(before: address, in: text).text.trimmingCharacters(in: .whitespaces).hasPrefix("|") { return true }
        // A table's rows need no pipe at their start: then the header over its dashes tells one from a sentence with a pipe.
        func content(ofLineAt location: Int) -> String {
            let line = text.substring(with: text.lineRange(for: NSRange(location: location, length: 0)))
            return MarkdownQuoteSyntax.markersRemoved(from: line).content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let lineRange = text.lineRange(for: address.range)
        var line = content(ofLineAt: lineRange.location)
        guard line.contains("|") else { return false }
        if NSMaxRange(lineRange) < text.length, MarkdownTableSyntax.startsTable(header: line, delimiter: content(ofLineAt: NSMaxRange(lineRange))) {
            return true
        }
        var lineStart = lineRange.location
        while lineStart > 0 {
            lineStart = text.lineRange(for: NSRange(location: lineStart - 1, length: 0)).location
            let lineAbove = content(ofLineAt: lineStart)
            guard lineAbove.contains("|") else { return false }
            // Under a header that starts with a pipe, a line that does not ended the table.
            if MarkdownTableSyntax.startsTable(header: lineAbove, delimiter: line) { return !lineAbove.hasPrefix("|") }
            line = lineAbove
        }
        return false
    }

    /// Whether the text still holds the address where it was found, as when the menu opened.
    private static func isUnchanged(_ address: BareWebAddress, in text: NSString) -> Bool {
        NSMaxRange(address.range) <= text.length && bareAddress(at: address.range.location, in: text) == address
    }

    /// The address as written, in `<…>` when it holds parentheses, as Graphite writes a pasted link.
    private static func destination(of address: BareWebAddress, in text: NSString) -> String {
        let written = text.substring(with: address.range)
        let withScheme = written.contains("://") ? written : address.location.absoluteString
        return withScheme.contains("(") || withScheme.contains(")") ? "<\(withScheme)>" : withScheme
    }

    /// A title as a link's text: brackets escaped, and `|`, which a table cell or an embed's
    /// size would read, escaped too.
    private static func escapedLabel(_ title: String) -> String {
        title.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]").replacingOccurrences(of: "|", with: "\\|")
    }

    private static func lineContentLength(of line: NSString) -> Int {
        var length = line.length
        while length > 0, line.character(at: length - 1) == 0x0A || line.character(at: length - 1) == 0x0D { length -= 1 }
        return length
    }
}

/// The constant patterns of `WebLinkDetails` and `WebLinkEditing`; `StaticPatternTests` compiles every case.
enum WebLinkDetailsPattern: String, StaticPatternSet {
    case ogTitle = #"<meta\s[^>]*?property\s*=\s*["']og:title["'][^>]*?\scontent\s*=\s*"([^"]*)""#
    case ogTitleAfterContent = #"<meta\s[^>]*?content\s*=\s*"([^"]*)"[^>]*?\sproperty\s*=\s*["']og:title["']"#
    case title = #"<title[^>]*>([^<]*)</title>"#
    /// `<meta charset="…">`, or `<meta http-equiv="Content-Type" content="text/html; charset=…">`.
    case statedCharacterSet = #"<meta\s[^>]*?charset\s*=\s*["']?([A-Za-z0-9_:.-]+)"#
    /// What may come before an embed for it to be a block: indentation and a list marker.
    case listMarkerPrefix = #"^\s*(?:(?:[-*+]|[0-9]{1,9}[.)])\s+)?$"#

    var options: NSRegularExpression.Options { [.caseInsensitive] }
}
