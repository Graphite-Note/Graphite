/**
 * File: LivePreviewPictureShapes.swift
 * ------------------------------------
 * Layer: UI
 * Description: Where the pictures of a note in Live Preview are and which shape they have, read from the files' headers
 *              as the note opens, and the pictures the note scrolls to decoded before they come on screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// The shapes of one editor's pictures. A block of a picture reserves its height in the text before its view shows, and
/// the source tells only the width: every photo without one reserved 280 points and took 1,000 as it was decoded, under
/// the finger, so the text jumped at each picture scrolled to.
@MainActor
final class LivePreviewPictureShapes {
    struct Picture {
        let embed: EmbedReference
        let path: VaultPath
        let location: URL
    }

    /// What the shapes read describe: nothing is looked up again until one of these changes.
    private struct Reading: Equatable {
        let textRevision: Int
        let indexVersion: Int
        let note: VaultPath?
    }

    /// An embed as it is written: two embeds of one picture at two widths are found once.
    private struct Target: Hashable {
        let target: String
        let isWiki: Bool

        init(_ embed: EmbedReference) {
            target = embed.target
            isWiki = embed.isWiki
        }
    }

    /// How many pictures' heights are given to the text at once, so that a note of hundreds holds no frame.
    private static let picturesPerUpdate = 8

    private var lastReading: Reading?
    private var reading: Task<Void, Never>?
    private var note: VaultPath?
    private var foundPictures: [Target: (path: VaultPath, location: URL)] = [:]
    /// Found, and their blocks not told of yet: typing in the middle of a reading starts it again.
    private var untoldTargets: Set<Target> = []

    isolated deinit { reading?.cancel() }

    /// Width over height of the embed's picture; nil until its header was read, and for a file only in the cloud.
    func aspectRatio(of embed: EmbedReference) -> CGFloat? {
        foundPictures[Target(embed)].flatMap { found in ReadingPictureShapes.shared.aspectRatio(of: found.location) }
    }

    /// The embed's picture, once its shape is known: its file is then on the device.
    func picture(of embed: EmbedReference) -> Picture? {
        guard let found = foundPictures[Target(embed)], ReadingPictureShapes.shared.aspectRatio(of: found.location) != nil else { return nil }
        return Picture(embed: embed, path: found.path, location: found.location)
    }

    /// Reads the shapes of the pictures of `entries` not known yet, those from `firstLocation` on first, and tells which
    /// blocks they are in. Asked at every placement of the blocks; does nothing until the text or the index has changed.
    func read(in entries: [LivePreviewBlockEntry], from firstLocation: Int, textRevision: Int, environment: LivePreviewEnvironment,
              didRead: @escaping @MainActor (Set<LivePreviewBlockKey>) -> Void) {
        let newReading = Reading(textRevision: textRevision, indexVersion: environment.indexVersion, note: environment.notePath)
        guard newReading != lastReading else { return }
        lastReading = newReading
        if note != environment.notePath {
            // `![](images/plan.png)` names another picture in a note of another folder.
            foundPictures.removeAll()
            untoldTargets.removeAll()
            note = environment.notePath
        }
        let unknown = entries.flatMap { entry in
            Self.pictureEmbeds(of: entry.block).filter { embed in foundPictures[Target(embed)] == nil || untoldTargets.contains(Target(embed)) }
                .map { embed in (entry: entry, embed: embed) }
        }
        guard !unknown.isEmpty else { return }
        let ordered = unknown.filter { picture in picture.entry.range.location >= firstLocation }
            + unknown.filter { picture in picture.entry.range.location < firstLocation }.reversed()
        reading?.cancel()
        reading = Task { [weak self] in
            var readKeys: Set<LivePreviewBlockKey> = []
            for (index, picture) in ordered.enumerated() {
                if self?.foundPictures[Target(picture.embed)] == nil,
                   let path = await environment.resolve(picture.embed.target, picture.embed.isWiki),
                   let location = try? path.url(in: environment.root) { // A path outside the vault has no picture: the guessed room stays.
                    await Self.readShape(of: location)
                    guard !Task.isCancelled else { return }
                    self?.foundPictures[Target(picture.embed)] = (path, location)
                    self?.untoldTargets.insert(Target(picture.embed))
                }
                guard !Task.isCancelled else { return }
                readKeys.insert(picture.entry.key)
                if readKeys.count >= Self.picturesPerUpdate || index == ordered.count - 1 {
                    didRead(readKeys)
                    readKeys.removeAll()
                }
            }
            self?.untoldTargets.removeAll()
        }
    }

    @concurrent private static func readShape(of location: URL) async {
        ReadingPictureShapes.shared.read(location)
    }

    /// The pictures a block is made of: one on a line of its own, or those of a line of them.
    static func pictureEmbeds(of block: LivePreviewBlock) -> [EmbedReference] {
        let embeds: [EmbedReference] = switch block.kind {
        case .embed(let embed): [embed]
        case .imageLine(let pieces): pieces.compactMap { piece in if case .image(let embed) = piece { embed } else { nil } }
        case .frontmatter, .table, .mathBlock, .callout, .baseDefinition, .horizontalRule, .pluginCodeBlock, .mermaidDiagram, .webFrame, .htmlTable: []
        }
        return embeds.filter { embed in
            WebVideo(embed: embed) == nil
                && DocumentKind(fileExtension: (WikiLinkResolver.pathPart(embed.target) as NSString).pathExtension.lowercased()) == .image
        }
    }
}

/// Decodes the pictures a note is scrolled towards before their blocks come on screen. Views are made ahead only while the
/// note is still (`RenderedBlockLookahead`), so a flick through photos showed each one empty until it was decoded.
@MainActor
final class LivePreviewPictureLookahead {
    /// Blocks of pictures decoded ahead: a flick passes a screen of photos in the time a few are decoded, and more would
    /// push each other out of the decoded pictures kept (`ReadingImageCache`).
    static let blockCount = 3

    private struct Request: Hashable {
        let location: URL
        let pixelWidth: Int?
    }

    private var decodes: [Request: Task<Void, Never>] = [:]
    private var viewportStart: Int?

    isolated deinit { for decode in decodes.values { decode.cancel() } }

    /// The blocks of pictures next in the direction the viewport moved, nearest first.
    static func blocksAhead(of viewport: NSRange, movingUp: Bool, in entries: [LivePreviewBlockEntry]) -> [LivePreviewBlockEntry] {
        func holdsPictures(_ entry: LivePreviewBlockEntry) -> Bool { !LivePreviewPictureShapes.pictureEmbeds(of: entry.block).isEmpty }
        guard movingUp else {
            let firstBelow = LivePreviewBlockLookup.index(ofFirstElementAfter: NSMaxRange(viewport) - 1, in: entries, range: { entry in entry.range })
            return Array(entries[firstBelow...].lazy.filter(holdsPictures).prefix(blockCount))
        }
        let firstOnScreen = LivePreviewBlockLookup.index(ofElementContaining: viewport.location, in: entries, range: { entry in entry.range })
            ?? LivePreviewBlockLookup.index(ofFirstElementAfter: viewport.location, in: entries, range: { entry in entry.range })
        return Array(entries[..<firstOnScreen].reversed().lazy.filter(holdsPictures).prefix(blockCount))
    }

    /// The viewport is at `viewport` now: decodes the pictures next to come, and gives up those it turned away from.
    func viewportMoved(to viewport: NSRange, in entries: [LivePreviewBlockEntry], shapes: LivePreviewPictureShapes,
                       environment: LivePreviewEnvironment, displayScale: CGFloat) {
        guard viewport.location != viewportStart else { return }
        let movesUp = viewportStart.map { previousStart in viewport.location < previousStart } ?? false
        viewportStart = viewport.location
        var wanted: Set<Request> = []
        for entry in Self.blocksAhead(of: viewport, movingUp: movesUp, in: entries) {
            for picture in LivePreviewPictureShapes.pictureEmbeds(of: entry.block).compactMap(shapes.picture(of:)) {
                let pixelWidth = EmbeddedImageDisplayWidth.pixelWidth(columnWidth: environment.embeddedImageColumnWidth,
                                                                      displaySize: environment.shownDisplaySize(of: picture.embed), displayScale: displayScale)
                let request = Request(location: picture.location, pixelWidth: pixelWidth)
                wanted.insert(request)
                guard decodes[request] == nil,
                      ReadingImageCache.shared.lastThumbnail(for: picture.location, kind: .block, displayPixelWidth: pixelWidth) == nil else { continue }
                decodes[request] = Task { [weak self, root = environment.root, note = environment.notePath] in
                    _ = await LivePreviewEmbedImageLocations.lookUpPicture(for: picture.embed, path: picture.path, location: picture.location, in: root,
                                                                           from: note, displayPixelWidth: pixelWidth)
                    if !Task.isCancelled { self?.decodes[request] = nil }
                }
            }
        }
        for (request, decode) in decodes where !wanted.contains(request) {
            // Its view, once on screen, waits for the same decode, which goes on for it (`PictureDecodesUnderWay`).
            decode.cancel()
            decodes[request] = nil
        }
    }
}

extension EnvironmentValues {
    /// The shapes of the note's pictures, for the stand-in of one still being decoded.
    @Entry var livePreviewPictureShapes: LivePreviewPictureShapes? = nil
}
