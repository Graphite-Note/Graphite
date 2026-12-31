/**
 * File: LivePreviewPictureShapes.swift
 * ------------------------------------
 * Layer: UI
 * Description: Where the pictures of a note in Live Preview are and which shape they have, read from the files' headers
 *              as the note opens, and the pictures the note scrolls to decoded, and the next one's view made, before they come on screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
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
    /// The embeds without a file, as of the last index: looked for again at every key pressed otherwise.
    private var missingTargets: Set<Target> = []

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
        if newReading.indexVersion != lastReading?.indexVersion || newReading.note != lastReading?.note { missingTargets.removeAll() }
        lastReading = newReading
        if note != environment.notePath {
            // `![](images/plan.png)` names another picture in a note of another folder.
            foundPictures.removeAll()
            untoldTargets.removeAll()
            note = environment.notePath
        }
        let unknown = entries.flatMap { entry in
            Self.pictureEmbeds(of: entry.block).filter { embed in
                let target = Target(embed)
                return foundPictures[target] == nil ? !missingTargets.contains(target) : untoldTargets.contains(target)
            }.map { embed in (entry: entry, embed: embed) }
        }
        guard !unknown.isEmpty else { return }
        let ordered = unknown.filter { picture in picture.entry.range.location >= firstLocation }
            + unknown.filter { picture in picture.entry.range.location < firstLocation }.reversed()
        reading?.cancel()
        reading = Task { [weak self] in
            var readKeys: Set<LivePreviewBlockKey> = []
            for (index, picture) in ordered.enumerated() {
                await self?.find(picture.embed, environment: environment)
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

    /// Looks for the embed's picture and reads its shape, unless that is done.
    private func find(_ embed: EmbedReference, environment: LivePreviewEnvironment) async {
        let target = Target(embed)
        guard foundPictures[target] == nil, !missingTargets.contains(target) else { return }
        let path = await environment.resolve(embed.target, embed.isWiki)
        guard !Task.isCancelled else { return }
        guard let path, let location = try? path.url(in: environment.root) else { // A path outside the vault has no picture: the guessed room stays.
            missingTargets.insert(target)
            return
        }
        await Self.readShape(of: location)
        guard !Task.isCancelled else { return }
        foundPictures[target] = (path, location)
        untoldTargets.insert(target)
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
        let kind: ReadingThumbnailKind
        let pixelWidth: Int?
    }

    /// Where the pictures are shown, which decides how many pixels they are decoded with.
    struct Place: Equatable {
        let displayScale: CGFloat
        /// How wide a block's view is, which the squares of the phone's grids share; nil where there are none.
        var blockWidth: CGFloat? = nil
        let device: SettingsDevice
    }

    /// What the pictures next to come were last looked for by: a scroll within one paragraph or photo changes none of it.
    private struct Search: Equatable {
        let blocks: [LivePreviewBlockKey]
        let columnWidth: CGFloat?
        let place: Place
    }

    private var decodes: [Request: Task<Void, Never>] = [:]
    private var viewportStart: Int?
    private var lastSearch: Search?
    /// The block next to come, whose view is made once its pictures are decoded, and how; nil once asked for.
    private var nextView: (block: LivePreviewBlockKey, pictures: Set<Request>, make: @MainActor (LivePreviewBlockKey) -> Void)?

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

    /// The viewport is at `viewport` now: decodes the pictures next to come, and gives up those it turned away from. Once
    /// those of the very next block are decoded, `makeView` is called with it, outside this pass: made as it came on screen,
    /// the view took 10 ms of the frame that lays out and draws the text coming in too.
    func viewportMoved(to viewport: NSRange, in entries: [LivePreviewBlockEntry], shapes: LivePreviewPictureShapes,
                       environment: LivePreviewEnvironment, place: Place, makeView: (@MainActor (LivePreviewBlockKey) -> Void)? = nil) {
        guard viewport.location != viewportStart else { return }
        let hasScrolled = viewportStart != nil
        let movesUp = viewportStart.map { previousStart in viewport.location < previousStart } ?? false
        viewportStart = viewport.location
        let blocks = Self.blocksAhead(of: viewport, movingUp: movesUp, in: entries)
        let search = Search(blocks: blocks.map(\.key), columnWidth: environment.embeddedImageColumnWidth, place: place)
        guard search != lastSearch else { return }
        let picturesByBlock = blocks.map { entry in
            let tilePixelWidth = Self.tilePixelWidth(of: entry.block, in: place)
            return LivePreviewPictureShapes.pictureEmbeds(of: entry.block).map { embed in
                shapes.picture(of: embed).map { picture in
                    (picture, request(for: picture, environment: environment, displayScale: place.displayScale, tilePixelWidth: tilePixelWidth))
                }
            }
        }
        let known = picturesByBlock.joined().compactMap { picture in picture }
        for (picture, request) in known { decode(picture, for: request, environment: environment) }
        let wanted = Set(known.map(\.1))
        for (request, decode) in decodes where !wanted.contains(request) {
            // Its view, once on screen, waits for the same decode, which goes on for it (`PictureDecodesUnderWay`).
            decode.cancel()
            decodes[request] = nil
        }
        // Shapes are read as the note opens: until then the same blocks are looked at again.
        lastSearch = known.count == picturesByBlock.joined().count ? search : nil
        nextView = nil
        guard hasScrolled, let makeView, let next = blocks.first, let pictures = picturesByBlock.first,
              pictures.allSatisfy({ picture in picture != nil }) else { return }
        nextView = (next.key, Set(pictures.compactMap { picture in picture?.1 }), makeView)
        Task { [weak self] in self?.makeNextViewOnceDecoded() }
    }

    /// The pixels of a square of the grid the phone draws the block as; nil for a block drawn otherwise.
    private static func tilePixelWidth(of block: LivePreviewBlock, in place: Place) -> Int? {
        guard case .imageLine(let pieces) = block.kind, let blockWidth = place.blockWidth,
              let pictures = LivePreviewImageLineView.gridPictures(in: pieces, on: place.device) else { return nil }
        return PictureGridLayout.tilePixelWidth(count: pictures.count, width: blockWidth, displayScale: place.displayScale)
    }

    private func request(for picture: LivePreviewPictureShapes.Picture, environment: LivePreviewEnvironment, displayScale: CGFloat,
                         tilePixelWidth: Int?) -> Request {
        if let tilePixelWidth { return Request(location: picture.location, kind: .tile, pixelWidth: tilePixelWidth) }
        return Request(location: picture.location, kind: .block, pixelWidth: EmbeddedImageDisplayWidth.pixelWidth(
            columnWidth: environment.embeddedImageColumnWidth, displaySize: environment.shownDisplaySize(of: picture.embed), displayScale: displayScale))
    }

    /// Decodes the picture unless it is decoded, or being decoded, for that width.
    private func decode(_ picture: LivePreviewPictureShapes.Picture, for request: Request, environment: LivePreviewEnvironment) {
        if request.kind == .tile {
            // A tile starts with the picture its embed was found to be.
            PictureGridFindings.remember(PictureGridPicture(path: picture.path, location: picture.location, version: environment.fileVersion(of: picture.path)),
                                         for: LivePreviewImageLineView.gridSource(for: picture.embed, in: environment))
        }
        guard decodes[request] == nil,
              ReadingImageCache.shared.lastThumbnail(for: picture.location, kind: request.kind, displayPixelWidth: request.pixelWidth) == nil else { return }
        decodes[request] = Task { [weak self, root = environment.root, note = environment.notePath] in
            if request.kind == .tile {
                _ = try? await ReadingImageCache.shared.thumbnail(for: picture.location, kind: .tile, displayPixelWidth: request.pixelWidth) // Its tile tells.
            } else {
                _ = await LivePreviewEmbedImageLocations.lookUpPicture(for: picture.embed, path: picture.path, location: picture.location, in: root,
                                                                       from: note, displayPixelWidth: request.pixelWidth)
            }
            guard !Task.isCancelled else { return }
            self?.decodes[request] = nil
            self?.makeNextViewOnceDecoded()
        }
    }

    private func makeNextViewOnceDecoded() {
        guard let nextView, nextView.pictures.allSatisfy({ picture in decodes[picture] == nil }) else { return }
        self.nextView = nil
        nextView.make(nextView.block)
    }
}

extension EnvironmentValues {
    /// The shapes of the note's pictures, for the stand-in of one still being decoded.
    @Entry var livePreviewPictureShapes: LivePreviewPictureShapes? = nil
}
