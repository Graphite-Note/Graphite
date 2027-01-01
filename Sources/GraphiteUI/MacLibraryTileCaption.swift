/**
 * File: MacLibraryTileCaption.swift
 * ---------------------------------
 * Layer: UI
 * Description: The words under a tile's picture in the library's grid on the Mac, drawn in one go: a folder's tags or a
 *              note's icon, the name, the bookmark star and the date; and the sizes a tile is laid out with.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

/// What a tile says under its picture, read together so that a tile draws again only what changed.
struct MacLibraryTileWords: Equatable {
    let name: String
    let subtitle: String
    let isBookmarked: Bool
    /// The colors of a folder's tags, as the Finder shows them beside a name.
    let tagColors: [FolderColor]
    let noteIcon: NoteIcon?

    /// What stands before the name, with the space after it: the dots, or a note's icon.
    @MainActor var accessoryWidth: CGFloat {
        if !tagColors.isEmpty { return CGFloat(tagColors.count) * (MacLibraryTileMetrics.tagDotSide + MacLibraryTileMetrics.accessorySpacing) }
        guard let iconSize = MacLibraryNoteIcon.size(of: noteIcon) else { return 0 }
        return iconSize.width + MacLibraryTileMetrics.accessorySpacing
    }
}

extension MacLibraryTileWords {
    @MainActor
    init(of entry: VaultEntry, in grid: MacLibraryGridView, subtitle: String) {
        guard let inputs = grid.inputs else {
            self.init(name: entry.path.name, subtitle: subtitle, isBookmarked: false, tagColors: [], noteIcon: nil)
            return
        }
        self.init(name: inputs.entries.displayName(entry.path), subtitle: subtitle, isBookmarked: inputs.entries.isBookmarked(entry.path),
                  tagColors: entry.isDirectory ? Array(inputs.library.folderLooks.tagColors(of: entry.path).prefix(MacLibraryTileMetrics.maximumTagDots)) : [],
                  noteIcon: entry.isDirectory ? nil : inputs.noteIcons?.icon(of: entry.path))
    }
}

/// The sizes and fonts of a tile's parts, and the measuring of its name.
@MainActor
final class MacLibraryTileMetrics {
    /// Round the whole tile, inside the mark of a chosen one.
    static let cardPadding: CGFloat = 4
    /// Round the picture, inside the mark of a folder a drag is held over.
    static let artworkPadding: CGFloat = 6
    /// Between the picture, the name and the date.
    static let spacing: CGFloat = 6
    /// Between a tag's dot or a note's icon and the name.
    static let accessorySpacing: CGFloat = 4
    static let tagDotSide: CGFloat = 9
    static let maximumTagDots = 3
    static let noteIconPointSize: CGFloat = 13
    /// Between the bookmark star and the date.
    static let starSpacing: CGFloat = 3
    /// The most lines a name takes, and with the largest text sizes, where a line holds a word or two.
    nonisolated static let nameLineLimit = 2
    nonisolated static let accessibilityNameLineLimit = 6
    private static let nameDrawingOptions: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]

    let textScale: CGFloat
    let displayScale: CGFloat
    let nameLineLimit: Int
    let artworkHeight: CGFloat
    let nameFont: NSFont
    let subtitleFont: NSFont
    /// "In iCloud" under the cloud of a file that is not on this Mac.
    let kindCaptionFont: NSFont
    /// The height of a name of one line, how much a second one adds, and the height each line is drawn in: SwiftUI's own.
    private let nameLineHeight: CGFloat
    private let addedLineHeight: CGFloat
    let subtitleHeight: CGFloat
    private let nameParagraph: NSParagraphStyle

    init(textScale: CGFloat, displayScale: CGFloat, nameLineLimit: Int = nameLineLimit) {
        self.nameLineLimit = nameLineLimit
        self.textScale = textScale
        self.displayScale = displayScale
        artworkHeight = LibraryTileSize.artworkHeight(textScale: textScale)
        nameFont = .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize * textScale, weight: .medium)
        subtitleFont = .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .caption1).pointSize * textScale)
        kindCaptionFont = .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .caption2).pointSize * textScale)
        nameLineHeight = Self.lineHeight(of: nameFont)
        addedLineHeight = NSLayoutManager().defaultLineHeight(for: nameFont)
        subtitleHeight = Self.lineHeight(of: subtitleFont)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping
        // A line of Chinese or Thai is higher than one of Latin; as high as those, two of them would not fit.
        paragraph.maximumLineHeight = nameLineHeight
        nameParagraph = paragraph
    }

    /// The height SwiftUI gives a line of a font, and AppKit a line it draws.
    private static func lineHeight(of font: NSFont) -> CGFloat { font.ascender.rounded(.up) + (-font.descender).rounded(.up) }

    private func nameText(_ name: String) -> NSAttributedString {
        NSAttributedString(string: name, attributes: [.font: nameFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: nameParagraph])
    }

    /// Room for the most lines a name takes.
    private var nameHeightLimit: CGFloat { nameLineHeight * CGFloat(nameLineLimit) + 1 }

    /// The name's size in a tile `width` wide, beside dots or an icon that take `accessoryWidth`.
    func nameSize(_ name: String, tileWidth width: CGFloat, accessoryWidth: CGFloat) -> CGSize {
        let availableWidth = max(width - 2 * Self.cardPadding - accessoryWidth, 0)
        let bounds = nameText(name).boundingRect(with: CGSize(width: availableWidth, height: nameHeightLimit),
                                                 options: Self.nameDrawingOptions)
        let lineCount = min(max((bounds.height / nameLineHeight).rounded(), 1), CGFloat(nameLineLimit))
        return CGSize(width: min(roundedUp(bounds.width), availableWidth), height: nameLineHeight + (lineCount - 1) * addedLineHeight)
    }

    func drawName(_ name: String, in rect: CGRect) {
        // A little wider than measured, so that rounding cannot wrap the name anew.
        let drawnRect = CGRect(x: rect.minX - 0.5, y: rect.minY, width: rect.width + 1, height: nameHeightLimit)
        nameText(name).draw(with: drawnRect, options: Self.nameDrawingOptions)
    }

    /// Where the first line of a name stands, from the name's top.
    var nameBaseline: CGFloat { nameFont.ascender.rounded(.up) }

    /// How far a note's icon reaches above its name, which moves the name down.
    func accessoryRise(of words: MacLibraryTileWords) -> CGFloat {
        guard words.tagColors.isEmpty, let noteIcon = words.noteIcon else { return 0 }
        return max((MacLibraryNoteIcon.ascent(of: noteIcon) - nameBaseline).rounded(.up), 0)
    }

    /// Where the name starts, under the picture.
    var nameTop: CGFloat { Self.cardPadding + artworkHeight + 2 * Self.artworkPadding + Self.spacing }

    /// The tile's height around a name `nameHeight` high.
    func tileHeight(nameHeight: CGFloat) -> CGFloat { nameTop + nameHeight + Self.spacing + subtitleHeight + Self.cardPadding }

    /// The height of most tiles: a name of one line.
    var singleLineTileHeight: CGFloat { tileHeight(nameHeight: nameLineHeight) }

    private func roundedUp(_ length: CGFloat) -> CGFloat {
        let pixelsPerPoint = max(displayScale, 1)
        return (length * pixelsPerPoint).rounded(.up) / pixelsPerPoint
    }
}

/// The sizes of a note's own icon beside its name, and its drawing.
@MainActor
enum MacLibraryNoteIcon {
    private static var font: NSFont { .systemFont(ofSize: MacLibraryTileMetrics.noteIconPointSize) }

    /// The size an icon takes; nil for none, and for a symbol name the system does not have.
    static func size(of icon: NoteIcon?) -> CGSize? {
        switch icon {
        case .emoji(let emoji):
            let size = (emoji as NSString).size(withAttributes: [.font: font])
            return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
        case .symbol(let systemName): return symbolImage(named: systemName)?.size
        case .picture: return CGSize(width: MacLibraryTileMetrics.noteIconPointSize, height: MacLibraryTileMetrics.noteIconPointSize)
        case nil: return nil
        }
    }

    private static func symbolImage(named systemName: String) -> NSImage? {
        NSImage(systemSymbolName: systemName, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: MacLibraryTileMetrics.noteIconPointSize, weight: .regular))
    }

    /// How far an icon reaches above the line it stands on. A symbol's middle is the middle of a capital letter of its size.
    static func ascent(of icon: NoteIcon) -> CGFloat {
        switch icon {
        case .emoji: font.ascender.rounded(.up)
        case .symbol: size(of: icon).map { size in (font.capHeight + size.height) / 2 } ?? 0
        case .picture: MacLibraryTileMetrics.noteIconPointSize
        }
    }

    /// Draws `icon` from `leftEdge`, standing on the name's first baseline; `picture` is a picture icon's, once read.
    static func draw(_ icon: NoteIcon, picture: CGImage?, leftEdge: CGFloat, baseline: CGFloat, size: CGSize) {
        switch icon {
        case .emoji(let emoji):
            (emoji as NSString).draw(at: CGPoint(x: leftEdge, y: baseline - ascent(of: icon)), withAttributes: [.font: font])
        case .symbol(let systemName):
            symbolImage(named: systemName)?.drawSymbol(in: CGRect(origin: CGPoint(x: leftEdge, y: baseline - ascent(of: icon)), size: size),
                                                       color: .secondaryLabelColor)
        case .picture:
            guard let picture, picture.width > 0, picture.height > 0 else { return }
            let scale = min(size.width / CGFloat(picture.width), size.height / CGFloat(picture.height))
            let drawnSize = CGSize(width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * scale)
            NSImage(cgImage: picture, size: drawnSize)
                .drawUpright(in: CGRect(x: leftEdge + (size.width - drawnSize.width) / 2, y: baseline - (size.height + drawnSize.height) / 2,
                                        width: drawnSize.width, height: drawnSize.height))
        }
    }
}

/// The words of one tile as one drawing. It is as wide as its tile and starts at the name's top.
final class MacLibraryTileCaption: NSView {
    private(set) var words: MacLibraryTileWords?
    private var metrics: MacLibraryTileMetrics?
    private var isRightToLeft = false
    /// The width the name is measured for: the column's, which the view's own differs from by a part of a pixel.
    var tileWidth: CGFloat = 0 { didSet { if tileWidth != oldValue { needsDisplay = true } } }
    /// The picture of a picture icon, once read.
    private var iconPicture: CGImage?
    /// Reads that picture; ended when the caption shows another icon.
    private var iconPictureTask: Task<Void, Never>?

    override var isFlipped: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only.") }

    deinit { iconPictureTask?.cancel() }

    /// A click on the words is a click on the tile.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Shows `newWords`, nothing for nil; `icons` reads the picture of a picture icon.
    func show(_ newWords: MacLibraryTileWords?, metrics newMetrics: MacLibraryTileMetrics?, isRightToLeft newIsRightToLeft: Bool, icons: NoteIconCatalog?) {
        guard newWords != words || newMetrics !== metrics || newIsRightToLeft != isRightToLeft else { return }
        if newWords?.noteIcon != words?.noteIcon { readPicture(of: newWords?.noteIcon, from: icons) }
        words = newWords
        metrics = newMetrics
        isRightToLeft = newIsRightToLeft
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        if newSize != frame.size { needsDisplay = true }
        super.setFrameSize(newSize)
    }

    private func readPicture(of icon: NoteIcon?, from catalog: NoteIconCatalog?) {
        iconPictureTask?.cancel()
        iconPictureTask = nil
        iconPicture = nil
        guard case .picture(let source) = icon, let catalog, let location = catalog.pictureLocation(of: source) else { return }
        iconPictureTask = Task { [weak self] in
            let picture = try? await catalog.pictures.picture(at: location) // Unreadable: no icon, as an unknown symbol.
            guard !Task.isCancelled, let self, let picture else { return }
            iconPicture = picture.image
            needsDisplay = true
        }
    }

    // MARK: Drawing

    /// A place counted from the leading edge, which is the right one from right to left.
    private func placed(_ rect: CGRect) -> CGRect { isRightToLeft ? rect.offsetBy(dx: bounds.width - rect.minX - rect.maxX, dy: 0) : rect }

    override func draw(_ dirtyRect: NSRect) {
        guard let words, let metrics else { return }
        let nameSize = metrics.nameSize(words.name, tileWidth: tileWidth, accessoryWidth: words.accessoryWidth)
        let nameTop = metrics.accessoryRise(of: words)
        drawName(words, top: nameTop, size: nameSize, metrics: metrics)
        drawSubtitle(words, metrics: metrics, top: nameTop + nameSize.height + MacLibraryTileMetrics.spacing)
    }

    /// The dots or the icon and the name, together in the middle, the dots standing on the name's first baseline.
    private func drawName(_ words: MacLibraryTileWords, top: CGFloat, size: CGSize, metrics: MacLibraryTileMetrics) {
        var leading = (bounds.width - words.accessoryWidth - size.width) / 2
        let baseline = top + metrics.nameBaseline
        for tagColor in words.tagColors {
            let side = MacLibraryTileMetrics.tagDotSide
            NSColor(tagColor.tileColor).setFill()
            NSBezierPath(ovalIn: placed(CGRect(x: leading, y: baseline - side, width: side, height: side))).fill()
            leading += side + MacLibraryTileMetrics.accessorySpacing
        }
        if words.tagColors.isEmpty, let noteIcon = words.noteIcon, let iconSize = MacLibraryNoteIcon.size(of: noteIcon) {
            let place = placed(CGRect(x: leading, y: 0, width: iconSize.width, height: iconSize.height))
            MacLibraryNoteIcon.draw(noteIcon, picture: iconPicture, leftEdge: place.minX, baseline: baseline, size: iconSize)
            leading += iconSize.width + MacLibraryTileMetrics.accessorySpacing
        }
        metrics.drawName(words.name, in: placed(CGRect(x: leading, y: top, width: size.width, height: size.height)))
    }

    private func drawSubtitle(_ words: MacLibraryTileWords, metrics: MacLibraryTileMetrics, top: CGFloat) {
        let star = words.isBookmarked ? Self.star(of: metrics.subtitleFont) : nil
        let starWidth = star.map { image in image.size.width + MacLibraryTileMetrics.starSpacing } ?? 0
        let attributes: [NSAttributedString.Key: Any] = [.font: metrics.subtitleFont, .foregroundColor: NSColor.secondaryLabelColor]
        let text = words.subtitle as NSString, textWidth = text.size(withAttributes: attributes).width
        let leading = (bounds.width - starWidth - textWidth) / 2
        if let star {
            let starTop = top + metrics.subtitleFont.ascender - (metrics.subtitleFont.capHeight + star.size.height) / 2
            star.drawSymbol(in: placed(CGRect(origin: CGPoint(x: leading, y: starTop), size: star.size)), color: .secondaryLabelColor)
        }
        text.draw(at: placed(CGRect(x: leading + starWidth, y: top, width: textWidth, height: metrics.subtitleHeight)).origin, withAttributes: attributes)
    }

    private static func star(of font: NSFont) -> NSImage? {
        NSImage(systemSymbolName: "star.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .regular, scale: .small))
    }
}
#endif
