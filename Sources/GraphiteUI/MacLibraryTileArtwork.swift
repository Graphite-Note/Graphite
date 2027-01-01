/**
 * File: MacLibraryTileArtwork.swift
 * ---------------------------------
 * Layer: UI
 * Description: The picture of a tile in the library's grid on the Mac: a page, a picture, the file's kind or a folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore
import GraphiteApple

/// The picture of one tile. It reads the library's previews and looks itself, so a preview that arrives changes this view
/// alone and not the tile's words.
final class MacLibraryTileArtwork: NSView {
    /// What is drawn, apart from the pictures themselves.
    enum Shown: Equatable {
        case nothing
        /// The page's place while its picture is read.
        case blankPage
        /// A picture, or a note's page, on white paper edged with a hairline.
        case page
        /// The file's kind, for a file without a preview.
        case kindIcon(systemImage: String, caption: String?)
        case folder
    }

    private static let pageAspectRatio: CGFloat = 0.77
    private static let kindIconPointSize: CGFloat = 34
    /// Between a kind's symbol and its caption.
    private static let kindIconSpacing: CGFloat = 6
    /// How much of the picture's height the folder symbol's point size takes, and how much larger Apple's icon is, which has a
    /// margin round its folder.
    private static let folderSymbolShare: CGFloat = 0.8
    private static let appleIconShare: CGFloat = 1.25

    private(set) var shown = Shown.nothing
    /// The page's picture, or the folder.
    private(set) var picture: CGImage?
    /// The size the folder's picture is drawn at.
    private var folderSize = CGSize.zero
    private let pictureView = MacLibraryPictureView()
    /// The symbol and caption of a file's kind, made for the first file without a preview.
    private var kindSymbolView: NSImageView?
    private var kindCaption: NSTextField?

    private var entry: VaultEntry?
    private weak var grid: MacLibraryGridView?
    private let follower = LibraryTileValueFollower()

    override var isFlipped: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(pictureView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only.") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Shows the picture of `entry`; nil empties the view, before its tile is given to another file.
    func show(_ newEntry: VaultEntry?, in newGrid: MacLibraryGridView?) {
        grid = newGrid
        entry = newEntry
        if newEntry == nil { draw(.nothing, picture: nil) } else { update() }
    }

    /// Reads what is shown of the library now, and waits for its next change.
    func update() {
        guard let entry, let library = grid?.inputs?.library, let metrics = grid?.metrics else { return }
        if entry.isDirectory {
            follow(entry.path, in: library.folderLooks.tileImages)
            showFolder(entry.path, looks: library.folderLooks, metrics: metrics)
        } else {
            // A note's page is set with its preview.
            follow(entry.path, in: library.visiblePreviews)
            showFile(entry, library: library)
        }
    }

    private func follow<Value>(_ path: VaultPath, in values: LibraryTileValues<Value>) {
        follower.follow(path, in: values) { [weak self] in self?.update() }
    }

    private func showFolder(_ folder: VaultPath, looks: LibraryFolderLooks, metrics: MacLibraryTileMetrics) {
        // The look and the plain folder's icon are read together with the tile's words (`MacLibraryTile.readWords`).
        let look = looks.shownLook(of: folder)
        let tileImage: FolderTileImage? = switch look {
        case .plain: looks.plainFolderIcon.map(FolderTileImage.appleArt)
        case .drawnByFinder, .drawnByGraphite: looks.tileImages[folder]
        }
        let symbolPointSize = metrics.artworkHeight * Self.folderSymbolShare
        if case .appleArt(let art) = tileImage {
            folderSize = CGSize(width: symbolPointSize * Self.appleIconShare, height: symbolPointSize * Self.appleIconShare)
            return draw(.folder, picture: art)
        }
        let surroundings = LibraryFolderSurroundings(displayScale: metrics.displayScale, isDark: effectiveAppearance.isDark,
                                                     hasIncreasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
        // Its mark comes with the system's icon; one that could not be read is drawn with the mark by SwiftUI.
        let style = tileImage == nil && looks.isReadingPicture(of: folder) ? look.style.map { style in FolderStyle(color: style.color) } : look.style
        let drawing = grid?.folderPictures.picture(style: style, tileImage: tileImage, symbolPointSize: symbolPointSize, surroundings: surroundings) {
            var tint = NSColor((look.style?.color).tileColor)
            effectiveAppearance.performAsCurrentDrawingAppearance { tint = NSColor(cgColor: tint.cgColor) ?? tint }
            return Color(nsColor: tint)
        }
        folderSize = drawing.map { drawing in
            CGSize(width: CGFloat(drawing.width) / metrics.displayScale, height: CGFloat(drawing.height) / metrics.displayScale)
        } ?? .zero
        draw(.folder, picture: drawing)
    }

    private func showFile(_ entry: VaultEntry, library: LibraryModel) {
        switch library.visiblePreviews[entry.path] {
        case .picture(let picture): draw(.page, picture: picture)
        case .note:
            // The page is drawn with the preview; one that could not be drawn leaves its place blank.
            if let page = library.visibleNotePages[entry.path] { draw(.page, picture: page) } else { draw(.blankPage, picture: nil) }
        case .notDownloaded: draw(.kindIcon(systemImage: "icloud.and.arrow.down", caption: "In iCloud"), picture: nil)
        case .kindIcon: draw(.kindIcon(systemImage: entry.kind.librarySymbol, caption: nil), picture: nil)
        case nil: draw(.blankPage, picture: nil)
        }
    }

    private func draw(_ newShown: Shown, picture newPicture: CGImage?) {
        guard newShown != shown || newPicture !== picture else { return }
        if newShown != shown {
            shown = newShown
            showKindIcon()
        }
        picture = newPicture
        switch shown {
        case .nothing: pictureView.show(nil, ground: .none)
        case .blankPage, .kindIcon: pictureView.show(nil, ground: .blank)
        case .page: pictureView.show(newPicture, ground: .paper)
        case .folder: pictureView.show(newPicture, ground: .none)
        }
        needsLayout = true
    }

    private func showKindIcon() {
        guard case .kindIcon(let systemImage, let caption) = shown else {
            kindSymbolView?.isHidden = true
            kindCaption?.isHidden = true
            return
        }
        let symbolView = kindSymbolView ?? NSImageView()
        if kindSymbolView == nil {
            kindSymbolView = symbolView
            symbolView.contentTintColor = .secondaryLabelColor
            symbolView.setAccessibilityElement(false)
            addSubview(symbolView)
        }
        symbolView.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: Self.kindIconPointSize, weight: .light))
        symbolView.isHidden = false
        kindCaption?.isHidden = caption == nil
        guard let caption else { return }
        let label = kindCaption ?? NSTextField(labelWithString: "")
        if kindCaption == nil {
            kindCaption = label
            label.textColor = .secondaryLabelColor
            label.alignment = .center
            label.setAccessibilityElement(false)
            addSubview(label)
        }
        label.stringValue = caption
        label.isHidden = false
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        let page = backingAlignedRect(Self.fittedAtTheBottom(aspectRatio: Self.pageAspectRatio, in: bounds), options: .alignAllEdgesNearest)
        switch shown {
        case .page:
            // Edges on whole pixels.
            let aspectRatio = picture.map { picture in CGFloat(picture.width) / CGFloat(max(picture.height, 1)) } ?? Self.pageAspectRatio
            pictureView.frame = backingAlignedRect(Self.fittedAtTheBottom(aspectRatio: aspectRatio, in: bounds), options: .alignAllEdgesNearest)
        case .folder:
            pictureView.frame = CGRect(x: bounds.midX - folderSize.width / 2, y: bounds.midY - folderSize.height / 2,
                                       width: folderSize.width, height: folderSize.height)
        case .nothing, .blankPage, .kindIcon: pictureView.frame = page
        }
        layOutKindIcon(in: page)
    }

    private func layOutKindIcon(in page: CGRect) {
        guard case .kindIcon(_, let caption) = shown, let kindSymbolView else { return }
        kindCaption?.font = grid?.metrics?.kindCaptionFont
        let symbolSize = kindSymbolView.image?.size ?? .zero
        let captionHeight = caption == nil ? 0 : kindCaption?.fittingSize.height ?? 0
        let height = symbolSize.height + (caption == nil ? 0 : Self.kindIconSpacing + captionHeight)
        let top = page.midY - height / 2
        kindSymbolView.frame = CGRect(x: page.minX, y: top, width: page.width, height: symbolSize.height)
        kindCaption?.frame = CGRect(x: page.minX, y: top + height - captionHeight, width: page.width, height: captionHeight)
    }

    /// The largest rectangle of a shape that fits, standing on the lower edge as pages of different shapes stand on a shelf.
    private static func fittedAtTheBottom(aspectRatio: CGFloat, in bounds: CGRect) -> CGRect {
        let width = min(bounds.width, bounds.height * aspectRatio)
        let height = aspectRatio > 0 ? width / aspectRatio : 0
        return CGRect(x: bounds.midX - width / 2, y: bounds.maxY - height, width: width, height: height)
    }

    /// The folder's drawing has the appearance's own colors.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if shown == .folder { update() }
    }
}

extension NSAppearance {
    fileprivate var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

/// A picture as its layer's contents, on white paper edged with a hairline, on the grey of a page not read yet, or on nothing.
final class MacLibraryPictureView: NSView {
    enum Ground { case none, paper, blank }

    private static let pageCornerRadius: CGFloat = 4
    private static let edgeWidth: CGFloat = 0.5

    private var picture: CGImage?
    private var ground = Ground.none

    override var wantsUpdateLayer: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.cornerCurve = .continuous
        // A folder's icon is drawn at a third of its size.
        layer?.minificationFilter = .trilinear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only.") }

    func show(_ newPicture: CGImage?, ground newGround: Ground) {
        picture = newPicture
        ground = newGround
        needsDisplay = true
    }

    override func updateLayer() {
        guard let layer else { return }
        // Core Animation keeps its own copy of a picture's pixels for as long as the picture lives. A page is given to it as an
        // object of its own over the same pixels, so that copy goes when the tile leaves; folders of one look share theirs.
        layer.contents = ground == .paper ? picture?.copy() : picture
        layer.contentsGravity = ground == .paper ? .resize : .resizeAspect
        layer.cornerRadius = ground == .none ? 0 : Self.pageCornerRadius
        layer.masksToBounds = ground == .paper
        layer.borderWidth = ground == .paper ? Self.edgeWidth : 0
        layer.borderColor = NSColor.separatorColor.cgColor
        layer.backgroundColor = switch ground {
        case .none: nil
        case .paper: NSColor.white.cgColor
        case .blank: NSColor.quaternarySystemFill.cgColor
        }
    }
}
#endif
