/**
 * File: PictureGrid.swift
 * -----------------------
 * Layer: UI
 * Description: The phone's drawing of a line of pictures (`PictureRows`): square tiles in two or three columns, as the
 *              Photos app shows them, each opening the picture when tapped, in the reading view and in Live Preview.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 28/12/2026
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
    case embed(EmbedReference, key: String, find: @MainActor () async -> PictureGridPicture?)

    var identity: String {
        switch self {
        case .resolved(let picture): "\(picture.path.rawValue)-\(picture.version)"
        case .embed(_, let key, _): key
        }
    }
}

/// The pictures of a line as a grid of square tiles: two columns for two or four pictures,
/// three otherwise, a picture cropped to fill its square. A tap zooms into the picture as a tap on
/// a picture of its own line does.
struct PictureGridView: View {
    let pictures: [PictureGridTileSource]
    /// The room above and below the grid, which finding a tile under a finger counts (`TouchEmbedMoving`).
    static let verticalPadding: CGFloat = 2

    var body: some View {
        PictureGridLayout {
            ForEach(Array(pictures.enumerated()), id: \.offset) { _, source in
                PictureGridTile(source: source)
            }
        }
        .padding(.vertical, Self.verticalPadding)
    }
}

/// Square tiles in rows, as wide as the column, `spacing` apart.
struct PictureGridLayout: Layout {
    nonisolated static let spacing: CGFloat = 4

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

    /// Enough pixels for the square's shorter side whatever the picture's shape.
    private var displayPixelWidth: Int { Int((max(side, 1) * max(displayScale, 1) * 2).rounded(.up)) }

    var body: some View {
        Button(action: open) {
            // The quiet square is the stand-in: a wheel in every tile of a grid turned a line of pictures into a wall of wheels.
            RoundedRectangle(cornerRadius: 6)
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
                .clipShape(RoundedRectangle(cornerRadius: 6))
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
        .task(id: "\(source.identity)-\(displayPixelWidth)") { await load() }
    }

    private func frameInBlock(of picture: PictureGridPicture) -> some View {
        GeometryReader { geometry in
            Color.clear.preference(key: ZoomablePictureFrame.Key.self, value: [ZoomablePictureFrame(
                path: picture.path, frame: geometry.frame(in: .named(LivePreviewTableEditor.blockCoordinateSpaceName)),
                isEditableDrawing: thumbnail?.isEditableDrawing ?? false, shownImage: thumbnail?.image)])
        }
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
        case .embed(_, _, let find): found = await find()
        }
        guard !Task.isCancelled else { return }
        picture = found
        guard let found else { return didFail = true }
        if opensWhenFound {
            opensWhenFound = false
            imageActions?.viewImage(found.path)
        }
        if thumbnail == nil {
            // A picture decoded before shows at once, and only a new one fades in. One decoded for tiles of another size counts:
            // a picture dragged out of the line gives the ones left other tiles, and they are on screen already.
            thumbnail = ReadingImageCache.shared.lastThumbnail(for: found.location, kind: .tile, displayPixelWidth: displayPixelWidth)
                ?? ReadingImageCache.shared.latestThumbnail(for: found.location, kind: .tile)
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
