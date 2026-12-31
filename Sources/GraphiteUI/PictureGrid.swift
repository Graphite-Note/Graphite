/**
 * File: PictureGrid.swift
 * -----------------------
 * Layer: UI
 * Description: The phone's drawing of a line of pictures (`PictureRows`): square tiles in two or three columns, as the
 *              Photos app shows them, each opening the picture when tapped, in the reading view and in Live Preview.
 *
 * Authors: Bahey Shalash
 * Version: 0.12
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore

/// A picture of the vault found for a grid tile.
struct PictureGridPicture: Equatable, Sendable {
    let path: VaultPath
    let location: URL
    /// The drawing version it was looked up at, so a drawing saved since is decoded again.
    let version: Int
}

/// What a tile shows: a picture already found (the reading view looks its embeds up while it
/// builds), or an embed the tile looks up itself (Live Preview's views are made before that).
enum PictureGridTileSource {
    case resolved(PictureGridPicture)
    /// `indexVersion` counts the changes of the vault's index: a picture not found is looked up again after each.
    case embed(EmbedReference, key: String, indexVersion: Int, find: @MainActor () async -> PictureGridPicture?)

    var identity: String {
        switch self {
        case .resolved(let picture): "\(picture.path.rawValue)-\(picture.version)"
        case .embed(_, let key, _, _): key
        }
    }

    /// What a tile's lookup depends on: a missing picture may be in the index next time, as when a note opened right with its vault.
    func lookupIdentity(isMissing: Bool) -> String {
        guard isMissing, case .embed(_, let key, let indexVersion, _) = self else { return identity }
        return "\(key)-\(indexVersion)"
    }
}

/// The pictures grid tiles found last, by what they looked up, so that the tiles of a grid made anew start with their pictures.
/// Typing between two photos makes two grids of one, and its Undo one of two: each asked the index again and was gray meanwhile.
@MainActor
enum PictureGridFindings {
    private final class Finding {
        let picture: PictureGridPicture
        init(_ picture: PictureGridPicture) { self.picture = picture }
    }

    private static let findings: NSCache<NSString, Finding> = {
        let cache = NSCache<NSString, Finding>()
        cache.countLimit = 1000
        return cache
    }()

    /// What the tile shows as it appears; it looks the picture up as well, which corrects one that moved since.
    static func picture(for source: PictureGridTileSource) -> PictureGridPicture? {
        if case .resolved(let picture) = source { return picture }
        return findings.object(forKey: source.identity as NSString)?.picture
    }

    static func remember(_ picture: PictureGridPicture?, for source: PictureGridTileSource) {
        guard case .embed = source else { return }
        if let picture {
            findings.setObject(Finding(picture), forKey: source.identity as NSString)
        } else {
            findings.removeObject(forKey: source.identity as NSString)
        }
    }
}

/// The pictures of a line as a grid of square tiles: two columns for two or four pictures,
/// three otherwise, a picture cropped to fill its square. A tap zooms into the picture as a tap on
/// a picture of its own line does.
struct PictureGridView: View {
    let pictures: [PictureGridTileSource]
    /// The room above and below the grid, which finding a tile under a finger counts (`TouchEmbedMoving`).
    nonisolated static let verticalPadding: CGFloat = 2

    var body: some View {
        PictureGridLayout {
            ForEach(Array(pictures.enumerated()), id: \.offset) { index, source in
                PictureGridTile(source: source, index: index)
                    .modifier(PictureRoom())
            }
        }
        .modifier(PictureGapTapArea(pictureCount: pictures.count))
        .padding(.vertical, Self.verticalPadding)
    }

    /// Each tile's frame in a Live Preview block's view `width` wide.
    nonisolated static func tileFrames(count: Int, inBlockOfWidth width: CGFloat) -> [CGRect] {
        PictureGridLayout.frames(count: count, width: width).map { frame in
            frame.offsetBy(dx: 0, dy: RenderedBlockTableRoom.aroundOtherBlocks + verticalPadding)
        }
    }
}

/// In Live Preview, takes the taps between a grid's photos and on the band inside their edges for the cursor there
/// (`PictureGridCaret`). It is on top of the tiles: a button also takes touches a little outside itself, so that a tap in the
/// very middle of a gap opened a photo.
private struct PictureGapTapArea: ViewModifier {
    let pictureCount: Int
    /// How far around the grid a tile's button would still take a touch.
    nonisolated static let reachAroundGrid: CGFloat = 10
    @Environment(\.picturesGiveTheirEdgesToTheText) private var givesEdgesToTheText
    @Environment(\.renderedBlockMenuContext) private var menuContext

    func body(content: Content) -> some View {
        content.overlay {
            if givesEdgesToTheText {
                Color.clear
                    .contentShape(.interaction, PictureGapShape(pictureCount: pictureCount), eoFill: true)
                    .onTapGesture(coordinateSpace: .named(LivePreviewTableEditor.blockCoordinateSpaceName)) { point in
                        menuContext?.placeCaretBesidePicture?(point)
                    }
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A grid and a little around it, with the middles of its tiles left out by the even-odd rule.
struct PictureGapShape: Shape {
    let pictureCount: Int

    func path(in rect: CGRect) -> Path {
        var path = Path(rect.insetBy(dx: -PictureGapTapArea.reachAroundGrid, dy: -PictureGapTapArea.reachAroundGrid))
        for frame in PictureGridLayout.frames(count: pictureCount, width: rect.width) {
            let bandWidth = PictureEdgeTapBand.bandWidth(for: frame.size)
            path.addRect(frame.offsetBy(dx: rect.minX, dy: rect.minY).insetBy(dx: bandWidth, dy: bandWidth))
        }
        return path
    }
}

/// Square tiles in rows, as wide as the column, `spacing` apart.
struct PictureGridLayout: Layout {
    nonisolated static let spacing: CGFloat = 4
    nonisolated static let tileCornerRadius = GraphiteChrome.blockCornerRadius

    /// Two columns for two or four pictures (two by two), three for three and more.
    nonisolated static func columnCount(forPictureCount count: Int) -> Int {
        count == 2 || count == 4 ? 2 : min(max(count, 1), 3)
    }

    /// Each tile's frame for `count` pictures in a column `width` wide.
    nonisolated static func frames(count: Int, width: CGFloat) -> [CGRect] {
        let columns = columnCount(forPictureCount: count)
        let side = max(((width - spacing * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down), 1)
        return (0..<count).map { index in
            CGRect(x: CGFloat(index % columns) * (side + spacing), y: CGFloat(index / columns) * (side + spacing), width: side, height: side)
        }
    }

    /// Enough pixels for a tile's shorter side whatever its picture's shape.
    nonisolated static func tilePixelWidth(side: CGFloat, displayScale: CGFloat) -> Int {
        Int((max(side, 1) * max(displayScale, 1) * 2).rounded(.up))
    }

    /// The same for the tiles of `count` pictures in a column `width` wide, before they are laid out.
    nonisolated static func tilePixelWidth(count: Int, width: CGFloat, displayScale: CGFloat) -> Int {
        tilePixelWidth(side: frames(count: count, width: width).first?.width ?? width, displayScale: displayScale)
    }

    nonisolated static func height(count: Int, width: CGFloat) -> CGFloat {
        frames(count: count, width: width).last.map(\.maxY) ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { width in width.isFinite ? width : nil } ?? 320
        return CGSize(width: width, height: Self.height(count: subviews.count, width: width))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, Self.frames(count: subviews.count, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}

/// One square of the grid: the picture cropped to fill it, decoded for its size off the main
/// thread through the reading view's shared cache.
private struct PictureGridTile: View {
    let source: PictureGridTileSource
    /// Its place among the grid's pictures.
    let index: Int
    @Environment(\.readingImageActions) private var imageActions
    @Environment(\.displayScale) private var displayScale
    /// Set in a Live Preview block, whose own menu takes the long press.
    @Environment(\.renderedBlockMenuContext) private var blockMenuContext
    @Environment(\.colorScheme) private var colorScheme
    @State private var picture: PictureGridPicture?
    @State private var thumbnail: ReadingThumbnail?
    @State private var didFail = false
    @State private var side: CGFloat = 0
    /// Set by a tap on a tile whose picture is still being looked up: the picture opens once it is found.
    @State private var opensWhenFound = false

    init(source: PictureGridTileSource, index: Int) {
        self.source = source
        self.index = index
        let picture = PictureGridFindings.picture(for: source)
        _picture = State(initialValue: picture)
        _thumbnail = State(initialValue: picture.flatMap { picture in ReadingImageCache.shared.latestThumbnail(for: picture.location, kind: .tile) })
    }

    private var displayPixelWidth: Int { PictureGridLayout.tilePixelWidth(side: side, displayScale: displayScale) }

    var body: some View {
        Button(action: open) {
            // The quiet square is the stand-in: a wheel in every tile of a grid turned a line of pictures into a wall of wheels.
            RoundedRectangle(cornerRadius: PictureGridLayout.tileCornerRadius)
                .fill(.quaternary.opacity(0.5))
                .overlay {
                    if let thumbnail {
                        Image(decorative: thumbnail.image, scale: 1).resizable().scaledToFill()
                            .background {
                                if PicturePage.isWhiteInWindow(isDrawing: thumbnail.isEditableDrawing, isWindowDark: colorScheme == .dark) { Color.white }
                            }
                            .transition(.opacity)
                    } else if didFail {
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: PictureGridLayout.tileCornerRadius))
                // Where the picture viewer zooms out of and back into, known before the picture is decoded.
                .pictureAnchor(path: picture?.path, shownImage: thumbnail?.image)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressedFeedback)
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in side = width }
        // Where the square is, for the block's menu and drag: a long press lifts this picture, not the whole line, and
        // offers its commands.
        .background { if blockMenuContext != nil, let picture { frameInBlock(of: picture) } }
        .accessibilityElement()
        .accessibilityLabel(picture?.path.stem ?? "Picture")
        .accessibilityAddTraits([.isImage, .isButton])
        .accessibilityAction(.default, open)
        .accessibilityActions {
            if let blockMenuContext, blockMenuContext.writingItemsOfPicture != nil {
                ForEach(PictureWritingCommand.allCases, id: \.self) { command in
                    Button(command.title) { write(command, in: blockMenuContext) }
                }
            }
        }
        .modifier(PictureAccessibilityActions(path: picture?.path, actions: imageActions))
        .task(id: "\(source.lookupIdentity(isMissing: didFail))-\(displayPixelWidth)") { await load() }
    }

    private func frameInBlock(of picture: PictureGridPicture) -> some View {
        GeometryReader { geometry in
            Color.clear.preference(key: ZoomablePictureFrame.Key.self, value: [ZoomablePictureFrame(
                path: picture.path, frame: geometry.frame(in: .named(LivePreviewTableEditor.blockCoordinateSpaceName)),
                isEditableDrawing: thumbnail?.isEditableDrawing ?? false, shownImage: thumbnail?.image)])
        }
    }

    private func write(_ command: PictureWritingCommand, in blockMenuContext: RenderedBlockMenuContext) {
        // While another tile is still looked up the pictures drawn are not counted as the tiles are.
        guard let frames = blockMenuContext.drawnPictures?.frames, frames.indices.contains(index), frames[index].path == picture?.path else { return }
        blockMenuContext.writingItemsOfPicture?(index).first { item in item.title == command.title }?.action?()
    }

    private func open() {
        guard let picture else { return opensWhenFound = !didFail }
        imageActions?.viewImage(picture.path)
    }

    private func load() async {
        guard side > 0 else { return }
        let found: PictureGridPicture?
        switch source {
        case .resolved(let resolved): found = resolved
        case .embed(_, _, _, let find): found = await find()
        }
        guard !Task.isCancelled else { return }
        PictureGridFindings.remember(found, for: source)
        let isAnotherPicture = picture?.location != found?.location
        picture = found
        guard let found else {
            thumbnail = nil
            return didFail = true
        }
        if opensWhenFound {
            opensWhenFound = false
            imageActions?.viewImage(found.path)
        }
        if thumbnail == nil || isAnotherPicture {
            // A picture decoded before shows at once, and only a new one fades in. One decoded for tiles of another size counts:
            // a picture dragged out of the line gives the ones left other tiles, and they are on screen already.
            thumbnail = ReadingImageCache.shared.lastThumbnail(for: found.location, kind: .tile, displayPixelWidth: displayPixelWidth)
                ?? ReadingImageCache.shared.latestThumbnail(for: found.location, kind: .tile) ?? thumbnail
        }
        do {
            let decoded = try await ReadingImageCache.shared.thumbnail(for: found.location, kind: .tile, displayPixelWidth: displayPixelWidth)
            guard !Task.isCancelled else { return }
            withAnimation(thumbnail == nil ? GraphiteMotion.spring(for: .control) : nil) { thumbnail = decoded }
            didFail = false
        } catch {
            if !Task.isCancelled { didFail = true }
        }
    }
}
