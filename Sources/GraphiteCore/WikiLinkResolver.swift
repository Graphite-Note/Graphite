/**
 * File: WikiLinkResolver.swift
 * ----------------------------
 * Layer: Core
 * Description: What a written link means: its parts, the paths it can name and which file of several it means, as in Obsidian.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

import Foundation

public enum WikiLinkResolver {
    /// Splits a Wikilink's content at its first `|`. Inside a table the pipe is written
    /// `\|`, and that backslash is not part of the target; neither are spaces around the
    /// target (`[[Note | shown]]`), as in Obsidian.
    public static func targetAndLabel(of content: String) -> (target: String, label: String?) {
        let parts = content.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        var target = String(parts.first ?? "")
        if parts.count > 1, target.hasSuffix("\\") { target.removeLast() }
        return (withoutOuterSpaces(target), parts.count > 1 ? String(parts[1]) : nil)
    }

    /// The path of a link's target, without its heading or block and without spaces around it.
    public static func pathPart(_ target: String) -> String {
        guard target.utf8.contains(UInt8(ascii: "#")) else { return withoutOuterSpaces(target) }
        return withoutOuterSpaces(target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
    }

    private static func withoutOuterSpaces(_ text: some StringProtocol) -> String {
        guard text.first == " " || text.last == " " || text.first == "\t" || text.last == "\t" else { return String(text) }
        return text.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
    }

    /// Whether a link target is a web or app address (`https://example.com/page#top`,
    /// `mailto:a@b.c`) and not the name of a file: no file of the vault matches it, and following
    /// it must never create a note. The path part counts, as the lookups read it; a Markdown
    /// link's is also read percent-decoded.
    public static func isExternalAddress(_ target: String, isWiki: Bool) -> Bool {
        let writtenPart = pathPart(target)
        if URL(string: writtenPart)?.scheme != nil { return true }
        guard !isWiki, let decodedPart = writtenPart.removingPercentEncoding else { return false }
        return URL(string: decodedPart)?.scheme != nil
    }

    /// The address to open for a target that `isExternalAddress`, with its fragment.
    public static func externalLocation(of target: String, isWiki: Bool) -> URL? {
        guard isExternalAddress(target, isWiki: isWiki) else { return nil }
        return URL(string: target) ?? URL(string: pathPart(target))
    }

    /// Text for comparing names: file systems may store "é" as one character or as "e"
    /// plus an accent (as macOS often does), while links are typed with the first.
    public static func comparisonKey(_ text: String) -> String {
        // ASCII text is its own composed form. Foundation takes about a microsecond to say so, for every
        // name and link of a vault whenever its links are resolved.
        isASCII(text) ? text : text.precomposedStringWithCanonicalMapping
    }

    /// Whether every character is ASCII; false as well for text whose bytes Swift does not hold in one piece.
    static func isASCII(_ text: String) -> Bool {
        text.utf8.withContiguousStorageIfAvailable { bytes in bytes.allSatisfy { byte in byte < 0x80 } } ?? false
    }

    /// Text for matching names the way Obsidian does: ignoring case for every letter, not
    /// only ASCII, and whatever Unicode form the name is stored in. The index stores names
    /// and paths folded this way, so search compares them in SQL as the matcher does.
    public static func caseFoldedKey(_ text: String) -> String {
        // Lowercasing can leave a decomposed sequence, so normalization comes second.
        comparisonKey(text.lowercased())
    }

    /// The file names a link's path part may mean. A dot does not always start an
    /// extension (`[[Homework 2.1]]` is `Homework 2.1.md`), so both readings are tried,
    /// the file with the written extension first.
    public static func fileNameVariants(for part: String) -> [String] {
        // Without a dot there is no extension to ask Foundation for.
        let hasExtension = part.utf8.contains(UInt8(ascii: ".")) && !(part as NSString).pathExtension.isEmpty
        return hasExtension ? [part, part + ".md"] : [part + ".md", part]
    }

    /// A note's name or path as a link writes it: without `.md`, but for a note named as another file (`Report.pdf.md`), as
    /// `[[Report.pdf]]` means the PDF.
    public static func withoutNoteExtension(_ path: String) -> String {
        let shortened = (path as NSString).deletingPathExtension
        return DocumentKind(fileExtension: (shortened as NSString).pathExtension) == .other ? shortened : path
    }

    /// A Markdown link's path, already percent-decoded, as a link writes it: a `%` or a `#` of the name escaped, so reading it
    /// as a link neither decodes it a second time nor ends it at the `#`. The index keeps such paths decoded.
    public static func markdownTarget(forDecodedPath path: String) -> String {
        // Most names have neither, and the graph asks this for every Markdown link of the vault.
        guard path.utf8.contains(where: { unit in unit == UInt8(ascii: "%") || unit == UInt8(ascii: "#") }) else { return path }
        return path.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: "#", with: "%23")
    }

    /// A link to a file of the vault already found, to follow as a Markdown link (`isWiki` false): from the vault's root, with
    /// a `#` of its name or folders escaped. Its path followed as a wikilink ended there, and following `C# notes/Paper.pdf`
    /// made a note named C.
    public static func markdownTarget(for file: VaultPath, fragment: String? = nil) -> String {
        "/" + markdownTarget(forDecodedPath: file.rawValue) + (fragment.map { writtenFragment in "#" + writtenFragment } ?? "")
    }

    /// The files a link names by path, in the order Obsidian tries them: from the vault root,
    /// then beside the note, for each file-name reading. So `[[Note]]` in `Course/` means
    /// `Note.md` at the root when both it and `Course/Note.md` exist (`getLinkpathDest` in
    /// Obsidian 1.14.5). Wikilinks and Markdown links look in the same places, as in Obsidian,
    /// whose "absolute path in vault" Markdown links (which Graphite's link completion writes
    /// too) start at the root. A path starting with `./` or `../` is relative to the note
    /// only, and one starting with `/` is from the vault root only. A Markdown link's path is
    /// percent-decoded; a Wikilink's is not, as in Obsidian.
    public static func directCandidates(target: String, source: VaultPath, isWiki: Bool = true) -> [VaultPath] {
        // A Wikilink is written as the file is named: Obsidian decodes only Markdown links.
        let writtenPart = pathPart(target)
        var part = isWiki ? writtenPart : (writtenPart.removingPercentEncoding ?? writtenPart)
        if part.isEmpty { return [source] }
        // Only text with a colon can start with a scheme.
        guard !part.utf8.contains(UInt8(ascii: ":")) || URL(string: part)?.scheme == nil else { return [] }
        // `[[/Folder/Note]]` starts at the vault root, and only there; it is never joined
        // to the linking note's folder.
        if part.hasPrefix("/") {
            part = String(part.drop { character in character == "/" })
            guard !part.isEmpty else { return [] }
            return fileNameVariants(for: part).compactMap { fileNameVariant in try? VaultPath(fileNameVariant) }
        }
        let isRelativeToNote = isExplicitlyRelative(part)
        let sourceFolder = source.parent
        var paths: [VaultPath] = []
        for fileNameVariant in fileNameVariants(for: part) {
            if !isRelativeToNote, let fromVaultRoot = try? VaultPath(fileNameVariant), !paths.contains(fromVaultRoot) { paths.append(fromVaultRoot) }
            if let besideNote = try? sourceFolder.appending(fileNameVariant), !paths.contains(besideNote) { paths.append(besideNote) }
        }
        return paths
    }

    /// The files a link's name or partial path matches, the one it means first, as Obsidian
    /// orders them: files whose path starts with the linking note's folder, then the rest, the
    /// shortest path first within each. That is a plain prefix in Obsidian, which also takes
    /// `Course 2/` for a note in `Course`. Every resolver goes through this, so a link means
    /// one file wherever it is read: tapping it, an embed, backlinks, the graph, a base, a rename.
    public static func closestFirst(_ paths: [String], toNoteAt source: VaultPath) -> [String] {
        guard paths.count > 1 else { return paths }
        let sourceFolderKey = caseFoldedKey(source.parent.rawValue)
        return paths.map { path in (path: path, isNearSource: caseFoldedKey(path).hasPrefix(sourceFolderKey), length: path.utf16.count) }
            .sorted { leftMatch, rightMatch in
                if leftMatch.isNearSource != rightMatch.isNearSource { return leftMatch.isNearSource }
                if leftMatch.length != rightMatch.length { return leftMatch.length < rightMatch.length }
                return leftMatch.path < rightMatch.path
            }
            .map(\.path)
    }

    /// The first of `directCandidates` that is a file in the vault at `root`. A folder is not
    /// a link target: `[[Projects]]` beside a Projects folder names the note Projects.md, as
    /// in Obsidian, so a folder never stands in for a file that is missing.
    public static func existingDirectFile(target: String, source: VaultPath, isWiki: Bool = true, in root: URL) -> VaultPath? {
        for candidate in directCandidates(target: target, source: source, isWiki: isWiki) {
            guard let location = try? candidate.url(in: root) else { continue } // A candidate outside the vault names no file.
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: location.path, isDirectory: &isDirectory), !isDirectory.boolValue { return candidate }
        }
        return nil
    }

    /// The path from a note's folder to a file, for a link in that note. `[[Note]]` and `[[Folder/Note]]` name a file at the
    /// vault root before one beside the note, so where another file has the name the link starts with `./`, which names only the one beside it.
    static func relativeTarget(for path: VaultPath, from note: VaultPath, isNameUnique: Bool) -> String {
        let relativePath = path.relativePath(from: note.parent)
        return isNameUnique || isExplicitlyRelative(relativePath) ? relativePath : "./" + relativePath
    }

    /// Whether a link's path starts with `./` or `../`, which only the note's own folder
    /// can resolve.
    public static func isExplicitlyRelative(_ linkPath: String) -> Bool {
        linkPath == "." || linkPath == ".." || linkPath.hasPrefix("./") || linkPath.hasPrefix("../")
    }
}
