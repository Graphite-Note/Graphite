/**
 * File: LivePreviewPicturesKeptAsText.swift
 * -----------------------------------------
 * Layer: UI
 * Description: The pictures of the lines Live Preview keeps as text although they embed pictures, a quote's and a
 *              task's: their embeds, found again only when the text changes, and each picture looked up and decoded
 *              once, as an image line's view does, for the editor to draw among the line's text (HUNT-380). Also the
 *              pictures of the image line the cursor is on that its view had not decoded, or that were let go (HUNT-2121).
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 28/12/2026
 */

import Foundation
import GraphiteCore

/// The embeds of quotes and tasks in a note, and the lookups of their pictures, for one editor.
@MainActor
final class LivePreviewPicturesKeptAsText {
    /// The embeds, found again only when the text or its blocks changed.
    private var cache: (revision: Int, sourceLength: Int, embeds: [EmbedReference])?
    /// The targets whose picture is being found, or was not found.
    private var lookedUpTargets: Set<String> = []
    /// The note the targets were looked up from; from another folder, once the note is moved, they can name other pictures.
    private var lookedUpNote: VaultPath?

    /// The start of the image line the cursor is on, and the targets looked up since it came there.
    private var imageLineVisit: (lineStart: Int, targets: Set<String>)?

    /// The picture embeds of quotes and tasks outside the rendered blocks, their ranges counted in `source`.
    func embeds(in source: NSString, revision: Int, blockEntries: [LivePreviewBlockEntry]) -> [EmbedReference] {
        if let cache, cache.revision == revision, cache.sourceLength == source.length { return cache.embeds }
        let embeds = LivePreviewInlinePictures.embedsKeptAsText(in: source, outside: blockEntries)
        cache = (revision, source.length, embeds)
        return embeds
    }

    /// Finds and decodes the picture of `embed`, then tells `found` its target. Each target is looked up once while the
    /// editor shows the note at its path; a file found later shows when the note is opened again.
    func findPicture(of embed: EmbedReference, environment: LivePreviewEnvironment, columnWidth: CGFloat,
                     found: @escaping @MainActor (String) -> Void) {
        if lookedUpNote != environment.notePath {
            lookedUpNote = environment.notePath
            lookedUpTargets = []
        }
        guard lookedUpTargets.insert(embed.target).inserted else { return }
        lookUpPicture(of: embed, environment: environment, columnWidth: columnWidth, found: found)
    }

    /// Finds and decodes the picture of `embed`, on the image line starting at `lineStart`, then calls `found`. Each target
    /// is looked up once while the cursor stays on the line: with more pictures than the cache holds, looking one up lets
    /// another go, and the two would take turns without end.
    func findPicture(of embed: EmbedReference, onImageLineAt lineStart: Int, environment: LivePreviewEnvironment, columnWidth: CGFloat,
                     found: @escaping @MainActor (String) -> Void) {
        var targets = imageLineVisit.flatMap { visit in visit.lineStart == lineStart ? visit.targets : nil } ?? []
        guard targets.insert(embed.target).inserted else { return }
        imageLineVisit = (lineStart, targets)
        lookUpPicture(of: embed, environment: environment, columnWidth: columnWidth, found: found)
    }

    /// The cursor left the image line it was on: its pictures are looked up again when it comes back.
    func endImageLineVisit(unlessAt lineStart: Int?) {
        if imageLineVisit?.lineStart != lineStart { imageLineVisit = nil }
    }

    private func lookUpPicture(of embed: EmbedReference, environment: LivePreviewEnvironment, columnWidth: CGFloat,
                               found: @escaping @MainActor (String) -> Void) {
        let displayPixelWidth = Int((columnWidth * 3).rounded())
        Task { @MainActor in
            guard let path = await environment.resolve(embed.target, embed.isWiki), DocumentKind(path: path) == .image,
                  let location = try? path.url(in: environment.root), // A path outside the vault has no picture to draw.
                  case .found = await LivePreviewEmbedImageLocations.lookUpPicture(
                      for: embed, path: path, location: location, in: environment.root, from: environment.notePath,
                      displayPixelWidth: displayPixelWidth) else { return }
            found(embed.target)
        }
    }
}

extension MarkdownEditorStyling {
    /// The picture embeds of the note's quotes and tasks.
    func embedsKeptAsText(in source: NSString) -> [EmbedReference] {
        picturesKeptAsText.embeds(in: source, revision: textState.revision, blockEntries: textState.blockEntries)
    }

    /// Finds a quote's or a task's picture, then restyles the lines that embed it to draw it.
    func findPictureKeptAsText(_ embed: EmbedReference, environment: LivePreviewEnvironment, columnWidth: CGFloat,
                               in textView: any MarkdownStyledTextView) {
        picturesKeptAsText.findPicture(of: embed, environment: environment, columnWidth: columnWidth) { [weak self, weak textView] target in
            guard let self, let textView else { return }
            let source = self.currentSource(of: textView)
            let embedsOfTarget = self.embedsKeptAsText(in: source).filter { embedOfTarget in embedOfTarget.target == target }
            for embedOfTarget in embedsOfTarget where NSMaxRange(embedOfTarget.range) <= source.length {
                self.restyle(source.lineRange(for: embedOfTarget.range), in: textView)
            }
        }
    }

    /// Finds a picture of the image line at `lineStart` that is not at hand, then restyles the line to draw it, unless
    /// the selection has left it. Without this a photo the cursor reached before its view had decoded it stayed as its text.
    func findPictureOfImageLine(_ embed: EmbedReference, lineStart: Int, environment: LivePreviewEnvironment, columnWidth: CGFloat,
                                in textView: any MarkdownStyledTextView) {
        picturesKeptAsText.findPicture(of: embed, onImageLineAt: lineStart, environment: environment,
                                       columnWidth: columnWidth) { [weak self, weak textView] target in
            // While an edit waits to be styled, its own styling draws the picture.
            guard let self, let textView, self.canStyle(textView), !self.textState.hasUnstyledEdit,
                  let selection = self.revealedMarkup?.selection else { return }
            let source = self.currentSource(of: textView)
            for entry in self.textState.blockEntries where LivePreviewBlockActivity.isActive(blockRange: entry.range, selection: selection, in: source) {
                guard case .imageLine(let pieces) = entry.block.kind else { continue }
                let holdsTarget = pieces.contains { piece in if case .image(let embedOfLine) = piece { embedOfLine.target == target } else { false } }
                if holdsTarget { self.restyle(entry.range, in: textView) }
            }
        }
    }
}
