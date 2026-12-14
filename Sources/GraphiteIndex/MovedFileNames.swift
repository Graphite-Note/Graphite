/**
 * File: MovedFileNames.swift
 * --------------------------
 * Layer: Index
 * Description: The names and aliases by which a link can reach a file a move carries, so planning a move resolves only
 *              the links that may reach one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import GraphiteCore

/// The names and aliases by which a link can reach one of the files a move carries. A link that names none of them
/// reaches another file, so a note that stays where it is needs only its other links resolved: resolving a link costs a
/// file check and an index read, about 3 ms per linking note, and a folder of 3,210 notes, 11,046 notes linking into it,
/// was planned for minutes while its name stayed the old one.
struct MovedFileNames: Sendable {
    /// The moved files' folded names (`note.md`).
    let foldedNames: Set<String>
    /// The moved files' folded aliases, which Wikilinks may name.
    let foldedAliases: Set<String>

    init(moving paths: some Sequence<VaultPath>, foldedAliases: Set<String>) {
        foldedNames = Set(paths.map { path in WikiLinkResolver.caseFoldedKey(path.name) })
        self.foldedAliases = foldedAliases
    }

    /// Whether `link`, written in `source`, may reach a moved file: false only when no way the resolvers read its name
    /// (a path from the vault root or from `source`'s folder, the end of a path, a file's name with or without its
    /// extension, a note's alias) names one.
    func mayReach(_ link: NoteLink, from source: VaultPath) -> Bool {
        let directCandidates = WikiLinkResolver.directCandidates(target: link.target, source: source, isWiki: link.isWiki)
        if directCandidates.contains(where: { candidate in foldedNames.contains(WikiLinkResolver.caseFoldedKey(candidate.name)) }) { return true }
        let part = WikiLinkResolver.comparisonKey(VaultIndex.lookupPathPart(of: link.target, isWiki: link.isWiki))
        let lastName = part.split(separator: "/").last.map(String.init) ?? part
        if WikiLinkResolver.fileNameVariants(for: lastName).contains(where: { name in foldedNames.contains(WikiLinkResolver.caseFoldedKey(name)) }) {
            return true
        }
        return link.isWiki && foldedAliases.contains(WikiLinkResolver.caseFoldedKey(part))
    }
}
