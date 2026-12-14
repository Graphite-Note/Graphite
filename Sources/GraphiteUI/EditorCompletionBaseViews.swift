/**
 * File: EditorCompletionBaseViews.swift
 * -------------------------------------
 * Layer: UI
 * Description: The suggestions after `#` in a link to a base (`![[Courses.base#`): the base's view names, as the
 *              suggestions after `#` in a link to a note are its headings. Choosing one writes the view into the link.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

extension CompletionProvider {
    /// Whether the note part of a link names a base file, whose `#` part is a view rather than a heading.
    nonisolated static func namesABase(_ notePart: String) -> Bool {
        notePart.trimmingCharacters(in: .whitespaces).lowercased().hasSuffix(".base")
    }

    /// The views of the base a `Base.base#…` query names, ranked by the typed part.
    func baseViewItems(query: LinkQuery, viewQuery: String) async -> [CompletionItem] {
        guard let basePath = await workspace.resolveLink(query.notePart, from: session.path), DocumentKind(path: basePath) == .base,
              let snapshot = try? await workspace.store?.read(basePath, maximumBytes: MarkdownSession.maximumEditableBytes), // Unreadable: no views.
              let decoded = NoteTextEncoding.decode(snapshot.data) else { return [] }
        let yaml = decoded.text
        let viewNames = await Task.detached(priority: .userInitiated) { Self.viewNames(inBaseText: yaml) }.value
        let usesWikilinks = workspace.vaultSettings.usesWikilinks
        let candidates = viewNames.filter { name in !usesWikilinks || BaseEmbedViewEditing.isWritableInWikilink(name) }
        let ranked: [(name: String, match: FuzzyMatcher.Match?)] = viewQuery.isEmpty
            ? candidates.map { name in (name, nil) }
            : candidates.compactMap { name in FuzzyMatcher.match(viewQuery, in: name).map { match in (name, match) } }
                .sorted { left, right in (left.match?.score ?? 0) > (right.match?.score ?? 0) }
        return ranked.prefix(Self.maximumItemCount).enumerated().map { position, entry in
            let choice = Self.baseViewChoice(notePart: query.notePart, viewName: entry.name)
            return CompletionItem(id: "base-view-\(position)-\(entry.name)", title: entry.name, titleHighlights: entry.match?.matchedRanges ?? [],
                                  subtitle: basePath.name, systemImage: "tablecells") { [weak workspace] context in
                guard case .link(let currentQuery) = context, currentQuery.headingQuery != nil, currentQuery.notePart == query.notePart,
                      let workspace else { return [] }
                return [Self.linkEdit(query: currentQuery, choice: choice, usesWikilinks: workspace.vaultSettings.usesWikilinks)]
            }
        }
    }

    /// The names of a base's views, in the order the file lists them, each once. Empty when the file does not read.
    nonisolated static func viewNames(inBaseText yaml: String) -> [String] {
        guard let definition = try? BaseDefinition.parse(yaml) else { return [] } // A file that does not parse lists no views.
        var seen = Set<String>()
        return definition.views.map(\.name).filter { name in !name.isEmpty && seen.insert(name).inserted }
    }

    /// A view of the base the query names: its path keeps the extension a base's link has.
    nonisolated static func baseViewChoice(notePart: String, viewName: String) -> LinkChoice {
        LinkChoice(wikilinkTarget: notePart + "#" + viewName, markdownPath: notePart, fragment: viewName,
                   label: ((notePart as NSString).lastPathComponent as NSString).deletingPathExtension)
    }
}
