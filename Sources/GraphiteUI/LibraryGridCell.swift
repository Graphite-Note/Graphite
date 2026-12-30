/**
 * File: LibraryGridCell.swift
 * ---------------------------
 * Layer: UI
 * Description: A tile of the library's grid on the iPad and the iPhone as a reused collection view cell, drawn as the Files
 *              app draws one: the picture, the name with a folder's tags or a note's icon, the date and the bookmark star.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

#if os(iOS)
import SwiftUI
import UIKit
import GraphiteCore

/// Everything a tile shows but its picture, read together so that a cell redraws only what changed.
struct LibraryGridTileContent: Equatable {
    let name: String
    let subtitle: String
    let isBookmarked: Bool
    /// The colors of a folder's tags, as Finder and Files show them beside a name.
    let tagColors: [FolderColor]
    let noteIcon: NoteIcon?
    let selection: LibraryTileSelection

    /// What stands before the name, with the space after it: the dots, or a note's icon.
    @MainActor var accessoryWidth: CGFloat {
        if !tagColors.isEmpty { return CGFloat(tagColors.count) * (LibraryGridTileMetrics.tagDotSide + LibraryGridTileMetrics.accessorySpacing) }
        guard let iconSize = LibraryGridNoteIconView.size(of: noteIcon) else { return 0 }
        return iconSize.width + LibraryGridTileMetrics.accessorySpacing
    }
}

/// One tile. Its parts are plain views laid out by hand, kept when the cell is given to another file.
final class LibraryGridCell: UICollectionViewCell {
    static let cornerRadius: CGFloat = 12
    private static let artworkCornerRadius: CGFloat = 10
    /// How strongly the accent color fills a chosen tile.
    private static let markOpacity: CGFloat = 0.18
    /// Between the bookmark star and the date.
    private static let starSpacing: CGFloat = 3

    let artworkView = LibraryGridArtworkView()
    let nameLabel = UILabel()
    let subtitleLabel = UILabel()
    let noteIconView = LibraryGridNoteIconView()
    let selectionMark = LibraryGridSelectionMark()
    /// The accent color behind a chosen tile.
    let markView = UIView()
    /// Behind the picture of a folder a drag is held over.
    let dropTargetView = UIView()
    private let starView = UIImageView()
    private var tagDotViews: [UIView] = []

    private(set) var entry: VaultEntry?
    private(set) var content: LibraryGridTileContent?
    private weak var grid: LibraryGridController?
    private let itemCountFollower = LibraryTileValueFollower()
    private var nameSize = CGSize.zero
    private var isNextChangeAnimated = true
    /// The width the name was measured in; nil when it has to be measured again.
    private var measuredWidth: CGFloat?
    /// The entry the library was told is on screen with this cell; the grid tells it when the cell leaves.
    var displayedEntry: VaultEntry?

    /// Whether a drag is held over this folder.
    var isDropTargeted = false { didSet { if isDropTargeted != oldValue { showDropTarget() } } }

    /// The mark fades in behind a folder held under a drag, and the folder swells a little, as in Files.
    private func showDropTarget() {
        let scale = isDropTargeted && !GraphiteMotion.isReduced ? LibraryFolderSpringLoading.targetedArtworkScale : 1
        dropTargetView.isHidden = !isDropTargeted
        if !isDropTargeted { dropTargetView.alpha = 0 }
        GraphiteMotion.animate(window == nil ? nil : GraphiteMotion.animation(for: .control)) { [dropTargetView, artworkView, isDropTargeted] in
            dropTargetView.alpha = isDropTargeted ? 1 : 0
            artworkView.transform = CGAffineTransform(scaleX: scale, y: scale)
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        hoverStyle = UIHoverStyle(effect: .highlight, shape: .rect(cornerRadius: Self.cornerRadius))
        markView.layer.cornerRadius = Self.cornerRadius
        dropTargetView.layer.cornerRadius = Self.artworkCornerRadius
        dropTargetView.backgroundColor = .secondarySystemFill
        dropTargetView.isHidden = true
        dropTargetView.alpha = 0
        markView.alpha = 0
        nameLabel.textAlignment = .center
        nameLabel.textColor = .label
        subtitleLabel.textAlignment = .center
        subtitleLabel.textColor = .secondaryLabel
        starView.tintColor = .secondaryLabel
        starView.contentMode = .center
        starView.isHidden = true
        for view in [markView, dropTargetView] { view.layer.cornerCurve = .continuous }
        for view in [markView, dropTargetView, artworkView, selectionMark, noteIconView, nameLabel, starView, subtitleLabel] {
            view.isAccessibilityElement = false
            contentView.addSubview(view)
        }
    }

    required init?(coder: NSCoder) { nil }

    // MARK: Which tile

    /// Gives the cell a tile, or the newer version of the one it shows; a change of the choice is animated unless the tile
    /// only comes on screen.
    func show(_ newEntry: VaultEntry, in grid: LibraryGridController, isAnimated: Bool = true) {
        if !isAnimated { isNextChangeAnimated = false }
        self.grid = grid
        entry = newEntry
        artworkView.show(newEntry, in: grid)
        setNeedsUpdateProperties()
    }

    /// Lets go of everything the tile before showed, so none of it is seen, spoken or acted on with the next one.
    override func prepareForReuse() {
        super.prepareForReuse()
        entry = nil
        content = nil
        isDropTargeted = false
        for view in [contentView, markView, selectionMark, dropTargetView, artworkView] { view.layer.removeAllAnimations() }
        dropTargetView.isHidden = true
        dropTargetView.alpha = 0
        artworkView.transform = .identity
        contentView.alpha = 1
        contentView.transform = .identity
        markView.alpha = 0
        selectionMark.show(.notSelecting, accentColor: .tintColor, isAnimated: false)
        nameLabel.text = nil
        subtitleLabel.text = nil
        starView.isHidden = true
        noteIconView.show(nil, from: nil)
        showTagDots([])
        artworkView.show(nil, in: nil)
    }

    /// Reads what the tile shows; UIKit calls this again when anything read here changes.
    override func updateProperties() {
        super.updateProperties()
        guard let entry, let grid, let metrics = grid.metrics else { return }
        if entry.isDirectory, let itemCounts = grid.inputs?.library.folderItemCounts.counts {
            itemCountFollower.follow(entry.path, in: itemCounts) { [weak self] in self?.setNeedsUpdateProperties() }
        }
        let newContent = grid.content(of: entry)
        show(newContent, metrics: metrics, accentColor: grid.accentColor, icons: grid.inputs?.noteIcons)
        grid.tileContentWasRead(of: entry, newContent)
    }

    private func show(_ newContent: LibraryGridTileContent, metrics: LibraryGridTileMetrics, accentColor: UIColor, icons: NoteIconCatalog?) {
        let isAnimated = content != nil && window != nil && isNextChangeAnimated && content?.selection != newContent.selection
        isNextChangeAnimated = true
        if nameLabel.font != metrics.nameFont {
            nameLabel.font = metrics.nameFont
            nameLabel.numberOfLines = metrics.nameLineLimit
            subtitleLabel.font = metrics.subtitleFont
            starView.image = UIImage(systemName: "star.fill", withConfiguration: UIImage.SymbolConfiguration(font: metrics.subtitleFont, scale: .small))
        }
        if content?.name != newContent.name { nameLabel.text = newContent.name }
        if content?.subtitle != newContent.subtitle { subtitleLabel.text = newContent.subtitle }
        starView.isHidden = !newContent.isBookmarked
        if content?.tagColors != newContent.tagColors { showTagDots(newContent.tagColors) }
        noteIconView.show(newContent.noteIcon, from: icons)
        markView.backgroundColor = accentColor.withAlphaComponent(Self.markOpacity)
        selectionMark.show(newContent.selection, accentColor: accentColor, isAnimated: isAnimated)
        let markAlpha: CGFloat = newContent.selection.isMarked ? 1 : 0
        if isAnimated {
            UIView.animate(GraphiteMotion.spring(for: .control)) { self.markView.alpha = markAlpha }
        } else {
            markView.alpha = markAlpha
        }
        content = newContent
        measuredWidth = nil
        setNeedsLayout()
    }

    private func showTagDots(_ colors: [FolderColor]) {
        while tagDotViews.count < colors.count {
            let dotView = UIView()
            dotView.layer.cornerRadius = LibraryGridTileMetrics.tagDotSide / 2
            contentView.addSubview(dotView)
            tagDotViews.append(dotView)
        }
        for (dotIndex, dotView) in tagDotViews.enumerated() {
            dotView.isHidden = dotIndex >= colors.count
            if dotIndex < colors.count { dotView.backgroundColor = UIColor(colors[dotIndex].tileColor) }
        }
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let metrics = grid?.metrics, let content else { return }
        let width = contentView.bounds.width
        if measuredWidth != width {
            measuredWidth = width
            nameSize = metrics.nameSize(content.name, tileWidth: width, accessoryWidth: content.accessoryWidth)
        }
        let cardPadding = LibraryGridTileMetrics.cardPadding
        let artworkArea = CGRect(x: cardPadding, y: cardPadding, width: width - 2 * cardPadding,
                                 height: metrics.sizing.artworkHeight + 2 * LibraryGridTileMetrics.artworkPadding)
        markView.frame = contentView.bounds
        dropTargetView.frame = artworkArea
        // Placed by bounds and centre, which hold under the swelling of a drop target's picture; a frame does not.
        let pictureArea = artworkArea.insetBy(dx: LibraryGridTileMetrics.artworkPadding, dy: LibraryGridTileMetrics.artworkPadding)
        artworkView.bounds = CGRect(origin: .zero, size: pictureArea.size)
        artworkView.center = CGPoint(x: pictureArea.midX, y: pictureArea.midY)
        selectionMark.place(inLowerCornerOf: artworkArea, isRightToLeft: isRightToLeft)
        layOutName(content, metrics: metrics, width: width)
        layOutSubtitle(metrics: metrics, width: width, top: metrics.nameTop + nameSize.height + LibraryGridTileMetrics.spacing)
    }

    private var isRightToLeft: Bool { grid?.inputs?.isRightToLeft == true }

    /// A place in the tile counted from its leading edge, which is the right one from right to left.
    private func placed(_ frame: CGRect) -> CGRect {
        isRightToLeft ? frame.offsetBy(dx: contentView.bounds.width - frame.minX - frame.maxX, dy: 0) : frame
    }

    /// The dots or the icon and the name, together in the middle, the dots standing on the name's first baseline.
    private func layOutName(_ content: LibraryGridTileContent, metrics: LibraryGridTileMetrics, width: CGFloat) {
        let accessoryWidth = content.accessoryWidth
        var leading = (width - accessoryWidth - nameSize.width) / 2
        let baseline = metrics.nameTop + metrics.nameFont.ascender
        for dotView in tagDotViews.prefix(content.tagColors.count) {
            let side = LibraryGridTileMetrics.tagDotSide
            dotView.frame = placed(CGRect(x: leading, y: baseline - side, width: side, height: side))
            leading += side + LibraryGridTileMetrics.accessorySpacing
        }
        if content.tagColors.isEmpty, let noteIcon = content.noteIcon, let iconSize = LibraryGridNoteIconView.size(of: noteIcon) {
            let iconTop = baseline - iconSize.height + LibraryGridNoteIconView.baselineFromBottom(of: noteIcon)
            noteIconView.frame = placed(CGRect(origin: CGPoint(x: leading, y: iconTop), size: iconSize))
            leading += iconSize.width + LibraryGridTileMetrics.accessorySpacing
        }
        nameLabel.frame = placed(CGRect(origin: CGPoint(x: leading, y: metrics.nameTop), size: nameSize))
    }

    private func layOutSubtitle(metrics: LibraryGridTileMetrics, width: CGFloat, top: CGFloat) {
        let starWidth = starView.isHidden ? 0 : (starView.image?.size.width ?? 0) + Self.starSpacing
        let availableWidth = width - 2 * LibraryGridTileMetrics.cardPadding - starWidth
        let textWidth = min(subtitleLabel.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: metrics.subtitleHeight)).width, availableWidth)
        let leading = (width - starWidth - textWidth) / 2
        starView.frame = placed(CGRect(x: leading, y: top, width: max(starWidth - Self.starSpacing, 0), height: metrics.subtitleHeight))
        subtitleLabel.frame = placed(CGRect(x: leading + starWidth, y: top, width: textWidth, height: metrics.subtitleHeight))
    }

    // MARK: Pressing

    /// The tile dims and shrinks a little under the finger at once, as `PressedFeedbackButtonStyle` draws a button; the release eases back.
    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            let contentView = contentView
            if isHighlighted {
                contentView.alpha = PressedFeedbackButtonStyle.pressedOpacity
                if !GraphiteMotion.isReduced {
                    contentView.transform = CGAffineTransform(scaleX: PressedFeedbackButtonStyle.pressedScale, y: PressedFeedbackButtonStyle.pressedScale)
                }
            } else {
                UIView.animate(GraphiteMotion.spring(for: .control)) {
                    contentView.alpha = 1
                    contentView.transform = .identity
                }
            }
        }
    }

    // MARK: Accessibility, read when an assistive technology asks

    override var accessibilityLabel: String? {
        get { entry.flatMap { entry in grid?.spokenLabel(of: entry) } }
        set { super.accessibilityLabel = newValue }
    }

    /// The bookmark is spoken once, as the value; the star beside the date is decoration.
    override var accessibilityValue: String? {
        get { entry.map { entry in grid?.inputs?.entries.isBookmarked(entry.path) == true ? "Bookmarked" : "" } }
        set { super.accessibilityValue = newValue }
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get { selection.isMarked ? [.button, .selected] : .button }
        set { super.accessibilityTraits = newValue }
    }

    override var accessibilityHint: String? {
        get { selection.isSelecting ? (selection == .chosen ? "Deselects it." : "Selects it.") : "" }
        set { super.accessibilityHint = newValue }
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get { entry.flatMap { entry in grid?.accessibilityActions(of: entry, in: self) } }
        set { super.accessibilityCustomActions = newValue }
    }

    override func accessibilityActivate() -> Bool {
        guard let entry, let grid else { return false }
        grid.activate(entry)
        return true
    }

    /// Whether the tile is chosen now, whatever the cell drew last.
    private var selection: LibraryTileSelection { entry.flatMap { entry in grid?.selection(of: entry) } ?? .notSelecting }
}

/// The empty circle of a tile that can be chosen, and the checked one of a chosen tile, in the picture's lower corner.
final class LibraryGridSelectionMark: UIView {
    private static let padding: CGFloat = 4
    /// The empty circle's own ground, which reads on any picture.
    private static let groundOpacity: CGFloat = 0.7

    let imageView = UIImageView()
    private let groundView = UIView()
    private(set) var selection = LibraryTileSelection.notSelecting
    private var accentColor: UIColor?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        alpha = 0
        groundView.backgroundColor = .systemBackground.withAlphaComponent(Self.groundOpacity)
        imageView.contentMode = .center
        addSubview(groundView)
        addSubview(imageView)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ newSelection: LibraryTileSelection, accentColor newAccentColor: UIColor, isAnimated: Bool) {
        guard newSelection != selection || newAccentColor != accentColor else { return }
        let wasShown = selection.isSelecting
        selection = newSelection
        accentColor = newAccentColor
        if newSelection.isSelecting {
            let image = Self.image(isChosen: newSelection == .chosen, accentColor: newAccentColor)
            if isAnimated, wasShown { imageView.setSymbolImage(image, contentTransition: .replace) } else { imageView.image = image }
            groundView.isHidden = newSelection == .chosen
        }
        let shownAlpha: CGFloat = newSelection.isSelecting ? 1 : 0
        if isAnimated { UIView.animate(GraphiteMotion.spring(for: .control)) { self.alpha = shownAlpha } } else { alpha = shownAlpha }
    }

    private static func image(isChosen: Bool, accentColor: UIColor) -> UIImage {
        let colors: [UIColor] = isChosen ? [.white, accentColor] : [.secondaryLabel]
        let configuration = UIImage.SymbolConfiguration(textStyle: .title3).applying(UIImage.SymbolConfiguration(paletteColors: colors))
        return UIImage(systemName: isChosen ? "checkmark.circle.fill" : "circle", withConfiguration: configuration) ?? UIImage()
    }

    /// Places the circle in the trailing lower corner of `area`.
    func place(inLowerCornerOf area: CGRect, isRightToLeft: Bool) {
        guard let size = imageView.image?.size else { return }
        let leftEdge = isRightToLeft ? area.minX + Self.padding : area.maxX - Self.padding - size.width
        frame = CGRect(x: leftEdge, y: area.maxY - Self.padding - size.height, width: size.width, height: size.height)
        imageView.frame = bounds
        groundView.frame = bounds
        groundView.layer.cornerRadius = min(bounds.width, bounds.height) / 2
    }
}
#endif
