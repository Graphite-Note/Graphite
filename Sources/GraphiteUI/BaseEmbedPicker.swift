/**
 * File: BaseEmbedPicker.swift
 * ---------------------------
 * Layer: UI
 * Description: Insert › Base…: a quick-switcher style list of the vault's bases with each of their views, whose choice
 *              writes `![[Name.base#View]]` into the note. The inline base moved to Insert › New Inline Base.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteIndex

/// One row of the picker: a base file, and one of its views (nil for a base whose views could not be read).
struct BaseEmbedChoice: Equatable, Sendable {
    let path: VaultPath
    let viewName: String?

    /// What the row shows and the query matches: `Courses › This course`, or the base's name alone.
    var title: String { viewName.map { name in path.stem + " › " + name } ?? path.stem }
}

enum BaseEmbedChoices {
    /// The rows for the vault's bases, in name order, each base followed by its views in the order its file lists them.
    /// `text` is a base file's text, nil when it could not be read.
    nonisolated static func choices(basePaths: [VaultPath], text: (VaultPath) -> String?) -> [BaseEmbedChoice] {
        basePaths.sorted { left, right in left.rawValue.localizedStandardCompare(right.rawValue) == .orderedAscending }.flatMap { path -> [BaseEmbedChoice] in
            let viewNames = text(path).map(CompletionProvider.viewNames(inBaseText:)) ?? []
            return viewNames.isEmpty ? [BaseEmbedChoice(path: path, viewName: nil)] : viewNames.map { name in BaseEmbedChoice(path: path, viewName: name) }
        }
    }
}

extension WorkspaceModel {
    /// The embed of a base's view for `note`, in the vault's link style and link format (`BaseEmbedViewEditing.embedText`).
    func baseEmbedText(for choice: BaseEmbedChoice, in note: VaultPath) async -> String {
        let target = LinkCompletion.linkTarget(for: choice.path, from: note, settings: vaultSettings, isNameUnique: await isNameUnique(choice.path, from: note))
        return BaseEmbedViewEditing.embedText(target: target, viewName: choice.viewName, usesWikilinks: vaultSettings.usesWikilinks)
    }

    /// Every base of the vault with its views, read from the files.
    func baseEmbedChoices() async -> [BaseEmbedChoice] {
        guard let index, let store else { return [] }
        let entries = (try? await index.fileEntries()) ?? [] // An index that cannot answer lists no bases.
        let basePaths = entries.map(\.path).filter { path in DocumentKind(path: path) == .base }
        var texts: [VaultPath: String] = [:]
        for path in basePaths {
            guard let snapshot = try? await store.read(path, maximumBytes: MarkdownSession.maximumEditableBytes) else { continue } // Listed by name.
            texts[path] = NoteTextEncoding.decode(snapshot.data)?.text
        }
        let readTexts = texts
        return await Task.detached(priority: .userInitiated) { BaseEmbedChoices.choices(basePaths: basePaths) { path in readTexts[path] } }.value
    }
}

/// What the picker reads from the vault and writes back, made from the workspace so the picker holds none.
struct BaseEmbedPickerSource {
    let choices: () async -> [BaseEmbedChoice]
    let embedText: (BaseEmbedChoice) async -> String

}

extension WorkspaceModel {
    /// What the picker of Insert › Base… reads and writes for the note at `notePath`.
    func baseEmbedPickerSource(notePath: VaultPath) -> BaseEmbedPickerSource {
        BaseEmbedPickerSource(choices: { [weak self] in await self?.baseEmbedChoices() ?? [] },
                              embedText: { [weak self] choice in await self?.baseEmbedText(for: choice, in: notePath) ?? "" })
    }
}

/// The list Insert › Base… opens over the note.
struct BaseEmbedPicker: View {
    let source: BaseEmbedPickerSource
    /// Puts the chosen base's embed into the note, on lines of its own.
    let insert: (String) -> Void
    let close: () -> Void
    @State private var query = ""
    @State private var choices: [BaseEmbedChoice] = []
    @State private var hasLoaded = false

    var body: some View {
        QuickPalette(prompt: "Find a base or a view…", query: $query, items: items, emptyMessage: emptyMessage, isUpdating: !hasLoaded, close: close)
            .task {
                choices = await source.choices()
                hasLoaded = true
            }
    }

    private var emptyMessage: String {
        if !hasLoaded { return "Reading the vault's bases…" }
        return choices.isEmpty ? "The vault has no bases yet. New Inline Base writes one into this note." : "No base or view matches."
    }

    private var items: [PaletteItem] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        if trimmedQuery.isEmpty { return choices.map { choice in item(for: choice, highlights: []) } }
        return choices.compactMap { choice in
            FuzzyMatcher.match(trimmedQuery, in: choice.title).map { match in item(for: choice, highlights: match.matchedRanges) }
        }
    }

    private func item(for choice: BaseEmbedChoice, highlights: [Range<Int>]) -> PaletteItem {
        let folder = choice.path.parent.rawValue
        return PaletteItem(id: choice.path.rawValue + "#" + (choice.viewName ?? ""), title: choice.title, titleHighlights: highlights,
                           subtitle: folder.isEmpty ? nil : folder, systemImage: "tablecells") { [source, insert] in
            Task {
                let embed = await source.embedText(choice)
                if !embed.isEmpty { insert(embed) }
            }
        }
    }
}

/// Shows the picker over the note's pane while Insert › Base… is open, as the quick switcher shows over the window.
struct BaseEmbedPickerPresentation: ViewModifier {
    @Binding var isPresented: Bool
    let source: BaseEmbedPickerSource
    let session: MarkdownSession

    func body(content: Content) -> some View {
        content.overlay {
            if isPresented {
                PaletteOverlay(close: { isPresented = false }) {
                    BaseEmbedPicker(source: source, insert: { [session] embed in session.insertBlockFromMenu(embed) }) { isPresented = false }
                }
            }
        }
    }
}
