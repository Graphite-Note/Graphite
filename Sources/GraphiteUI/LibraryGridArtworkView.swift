/**
 * File: LibraryGridArtworkView.swift
 * ----------------------------------
 * Layer: UI
 * Description: The picture part of a cell of the library's grid: a file's first page, picture or kind, or a folder in its
 *              look, as `LibraryFileArtwork` and `LibraryFolderArtwork` draw them in SwiftUI.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(iOS)
import SwiftUI
import UIKit
import GraphiteCore
import GraphiteApple

/// The picture of one tile. It reads the library's previews and looks where UIKit follows what is read
/// (`updateProperties`), so a preview that arrives changes this view alone and not the tile's name (HUNT-390).
final class LibraryGridArtworkView: UIView {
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
    private static let pageCornerRadius: CGFloat = 4
    private static let edgeWidth: CGFloat = 0.5
    /// Between a kind's symbol and its caption.
    private static let kindIconSpacing: CGFloat = 6
    private static let kindIconPointSize: CGFloat = 34
    /// How much of the picture's height the folder symbol's point size takes.
    private static let folderSymbolShare: CGFloat = 0.8

    /// The page's picture, or the folder.
    let imageView = UIImageView()
    /// The grey page behind a kind's symbol and in place of a picture being read.
    private let pageView = UIView()
    private let kindSymbolView = UIImageView()
    private let kindCaption = UILabel()

    private(set) var shown = Shown.nothing
    private var entry: VaultEntry?
    private weak var grid: LibraryGridController?
    private let follower = LibraryTileValueFollower()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for view in [pageView, imageView] {
            view.layer.cornerRadius = Self.pageCornerRadius
            view.layer.cornerCurve = .continuous
        }
        pageView.backgroundColor = .quaternarySystemFill
        kindSymbolView.tintColor = .secondaryLabel
        kindSymbolView.contentMode = .center
        kindCaption.textColor = .secondaryLabel
        kindCaption.textAlignment = .center
        kindCaption.isAccessibilityElement = false
        for view in [pageView, kindSymbolView, kindCaption, imageView] {
            view.isHidden = true
            addSubview(view)
        }
        let drawnTraits: [UITrait] = [UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self, UITraitDisplayScale.self]
        registerForTraitChanges(drawnTraits) { (view: LibraryGridArtworkView, _) in
            view.setNeedsUpdateProperties()
        }
    }

    required init?(coder: NSCoder) { nil }

    /// Shows the picture of `entry`; nil empties the view, before its cell is given to another tile.
    func show(_ entry: VaultEntry?, in grid: LibraryGridController?) {
        self.grid = grid
        guard entry != nil else {
            self.entry = nil
            draw(.nothing, image: nil)
            return
        }
        self.entry = entry
        setNeedsUpdateProperties()
    }

    override func updateProperties() {
        super.updateProperties()
        guard let entry, let inputs = grid?.inputs, let metrics = grid?.metrics else { return }
        let library = inputs.library
        if entry.isDirectory {
            follow(entry.path, in: library.folderLooks.tileImages)
            showFolder(entry.path, looks: library.folderLooks, metrics: metrics)
        } else {
            // A note's page is set with its preview.
            follow(entry.path, in: library.visiblePreviews)
            showFile(entry, library: library)
        }
        kindCaption.font = metrics.kindCaptionFont
    }

    private func follow<Value>(_ path: VaultPath, in values: LibraryTileValues<Value>) {
        follower.follow(path, in: values) { [weak self] in self?.setNeedsUpdateProperties() }
    }

    private func showFolder(_ folder: VaultPath, looks: LibraryFolderLooks, metrics: LibraryGridTileMetrics) {
        let look = looks.shownLook(of: folder)
        let tileImage: FolderTileImage? = switch look {
        case .plain: looks.plainFolderIcon.map(FolderTileImage.appleArt)
        case .drawnByFinder, .drawnByGraphite: looks.tileImages[folder]
        }
        let symbolPointSize = metrics.sizing.artworkHeight * Self.folderSymbolShare
        let picture = grid?.folderPictures.image(style: look.style, tileImage: tileImage, symbolPointSize: symbolPointSize, traits: traitCollection)
        draw(.folder, image: picture)
    }

    private func showFile(_ entry: VaultEntry, library: LibraryModel) {
        switch library.visiblePreviews[entry.path] {
        case .picture(let picture): draw(.page, image: UIImage(cgImage: picture))
        case .note:
            // The page is drawn with the preview; one that could not be drawn leaves its place blank.
            if let page = library.visibleNotePages[entry.path] { draw(.page, image: UIImage(cgImage: page)) } else { draw(.blankPage, image: nil) }
        case .notDownloaded: draw(.kindIcon(systemImage: "icloud.and.arrow.down", caption: "In iCloud"), image: nil)
        case .kindIcon: draw(.kindIcon(systemImage: entry.kind.librarySymbol, caption: nil), image: nil)
        case nil: draw(.blankPage, image: nil)
        }
    }

    private func draw(_ newShown: Shown, image: UIImage?) {
        if shown != newShown {
            shown = newShown
            let hasEdge = newShown == .page
            imageView.backgroundColor = hasEdge ? .white : nil
            imageView.layer.masksToBounds = hasEdge
            imageView.layer.borderWidth = hasEdge ? Self.edgeWidth : 0
            imageView.contentMode = hasEdge ? .scaleToFill : .center
            showKindIcon()
        }
        if shown == .page { imageView.layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor }
        if imageView.image?.cgImage !== image?.cgImage || imageView.image == nil || image == nil { imageView.image = image }
        imageView.isHidden = image == nil
        setNeedsLayout()
    }

    private func showKindIcon() {
        var kindImage: UIImage?
        var caption: String?
        if case .kindIcon(let systemImage, let kindCaption) = shown {
            kindImage = UIImage(systemName: systemImage, withConfiguration: UIImage.SymbolConfiguration(pointSize: Self.kindIconPointSize, weight: .light))
            caption = kindCaption
        }
        kindSymbolView.image = kindImage
        kindSymbolView.isHidden = kindImage == nil
        kindCaption.text = caption
        kindCaption.isHidden = caption == nil
        pageView.isHidden = kindImage == nil && shown != .blankPage
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let page = Self.fittedAtTheBottom(aspectRatio: Self.pageAspectRatio, in: bounds)
        pageView.frame = page
        if shown == .page, let size = imageView.image?.size, size.height > 0 {
            imageView.frame = Self.fittedAtTheBottom(aspectRatio: size.width / size.height, in: bounds)
        } else {
            imageView.frame = bounds
        }
        layOutKindIcon(in: page)
    }

    private func layOutKindIcon(in page: CGRect) {
        guard case .kindIcon(_, let caption) = shown else { return }
        let symbolSize = kindSymbolView.image?.size ?? .zero
        let captionSize = caption == nil ? .zero : kindCaption.sizeThatFits(page.size)
        let height = symbolSize.height + (caption == nil ? 0 : Self.kindIconSpacing + captionSize.height)
        let top = page.midY - height / 2
        kindSymbolView.frame = CGRect(x: page.minX, y: top, width: page.width, height: symbolSize.height)
        kindCaption.frame = CGRect(x: page.minX, y: top + height - captionSize.height, width: page.width, height: captionSize.height)
    }

    /// The largest rectangle of a shape that fits, standing on the lower edge as pages of different shapes stand on a shelf.
    private static func fittedAtTheBottom(aspectRatio: CGFloat, in bounds: CGRect) -> CGRect {
        let width = min(bounds.width, bounds.height * aspectRatio)
        let height = aspectRatio > 0 ? width / aspectRatio : 0
        return CGRect(x: bounds.midX - width / 2, y: bounds.maxY - height, width: width, height: height)
    }
}
#endif
