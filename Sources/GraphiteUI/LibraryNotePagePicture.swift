/**
 * File: LibraryNotePagePicture.swift
 * ----------------------------------
 * Layer: UI
 * Description: A note's tile as a picture for the library's grid: the page `LibraryNotePage` lays out, drawn off the main
 *              thread, so a row of notes that scrolls on screen lays no text out there.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// How the pages of notes are drawn for the tiles shown.
struct LibraryNotePageAppearance: Equatable, Sendable {
    /// The picture's height in pixels: the height of a tile's picture on this screen.
    let pixelHeight: Int
    /// The color of a finished task's box.
    let accentColor: Color.Resolved
    /// Whether the page's blocks without a letter of their own start at its right, as in `LibraryNotePage`: in a vault or an
    /// app that runs from right to left.
    var isRightToLeft = false
}

/// Draws the start of a note as a page of its reading view, light whatever the appearance, as paper is: the same blocks in
/// the same type sizes as `LibraryNotePage`, which the menu's preview and the tab overview show. What passes the page's
/// lower edge is cut there.
struct LibraryNotePagePicture {
    private let context: CGContext
    private let picture: CGImage?
    private let accentColor: PlatformColor
    /// The side blocks without a letter start from.
    private let isPageRightToLeft: Bool
    /// Whether the block being drawn starts at the right.
    private var isRightToLeft: Bool
    /// Where the next block starts.
    private var nextTop = LibraryNotePage.pageMarginPoints

    private static let pageSize = CGSize(width: LibraryNotePage.pageWidthPoints, height: LibraryNotePage.pageWidthPoints / LibraryNotePage.portraitAspectRatio)
    private static let contentWidth = LibraryNotePage.pageWidthPoints - 2 * LibraryNotePage.pageMarginPoints

    /// The page off the main thread; nil for a preview that is not a note's.
    @concurrent
    static func page(of preview: LibraryTilePreview, appearance: LibraryNotePageAppearance) async -> CGImage? {
        guard case .note(let summary, let picture) = preview, appearance.pixelHeight > 0, !Task.isCancelled else { return nil }
        return draw(summary, picture: picture, appearance: appearance)
    }

    static func draw(_ summary: NotePreviewSummary, picture: CGImage?, appearance: LibraryNotePageAppearance) -> CGImage? {
        let scale = CGFloat(appearance.pixelHeight) / pageSize.height
        let pixelSize = CGSize(width: (pageSize.width * scale).rounded(), height: CGFloat(appearance.pixelHeight))
        return LibraryNotePageDrawing.image(pixelSize: pixelSize) { context in
            context.scaleBy(x: scale, y: scale)
            var page = LibraryNotePagePicture(context: context, picture: picture, accentColor: PlatformColor(Color(appearance.accentColor)),
                                              isRightToLeft: appearance.isRightToLeft)
            page.draw(summary.blocks)
        }
    }

    private init(context: CGContext, picture: CGImage?, accentColor: PlatformColor, isRightToLeft: Bool) {
        self.context = context
        self.picture = picture
        self.accentColor = accentColor
        isPageRightToLeft = isRightToLeft
        self.isRightToLeft = isRightToLeft
    }

    // MARK: Blocks

    private mutating func draw(_ blocks: [NotePreviewSummary.Block]) {
        for block in blocks where nextTop < Self.pageSize.height {
            isRightToLeft = startsAtTheRight(block)
            let height = draw(block)
            if height > 0 { nextTop += height + LibraryNotePage.blockSpacingPoints }
        }
    }

    /// Code runs from left to right on every page.
    private func startsAtTheRight(_ block: NotePreviewSummary.Block) -> Bool {
        if case .code = block { return false }
        return FirstLetterDirection(of: HeadingShownText.text(of: block.readText)).map { direction in direction == .rightToLeft } ?? isPageRightToLeft
    }

    /// Draws a block at `nextTop`; its height.
    private func draw(_ block: NotePreviewSummary.Block) -> CGFloat {
        switch block {
        case .heading(let level, let text): drawHeading(level: level, text)
        case .paragraph(let text): draw(text, in: TextStyle(), leading: 0, top: nextTop)
        case .listItem(let marker, let depth, let text): drawListItem(marker: marker, depth: depth, text)
        case .task(let isDone, let depth, let text): drawTask(isDone: isDone, depth: depth, text)
        case .quote(let text): drawQuote(text)
        case .callout(let type, let title): drawCallout(type: type, title: title)
        case .code(let code): drawCode(code)
        case .rule: drawRule()
        case .picture: drawPicture()
        }
    }

    private func drawHeading(level: Int, _ text: AttributedString) -> CGFloat {
        let spaceAbove: CGFloat = level <= 2 ? 4 : 2
        let style = TextStyle(pointSize: LibraryNotePage.headingPointSize(level: level), weight: level <= 2 ? .bold : .semibold)
        return spaceAbove + draw(text, in: style, leading: 0, top: nextTop + spaceAbove)
    }

    private func drawListItem(marker: String, depth: Int, _ text: AttributedString) -> CGFloat {
        let leading = CGFloat(depth) * LibraryNotePage.listIndentPoints
        let markerText = AttributedString(marker), markerStyle = TextStyle(color: Self.secondaryColor)
        let markerWidth = size(of: markerText, in: markerStyle, width: Self.contentWidth).width
        _ = draw(markerText, in: markerStyle, leading: leading, top: nextTop)
        return draw(text, in: TextStyle(), leading: leading + markerWidth + LibraryNotePage.listMarkerSpacingPoints, top: nextTop)
    }

    private func drawTask(isDone: Bool, depth: Int, _ text: AttributedString) -> CGFloat {
        let leading = CGFloat(depth) * LibraryNotePage.listIndentPoints
        let boxWidth = drawSymbol(isDone ? "checkmark.square.fill" : "square", pointSize: 11, color: isDone ? accentColor : Self.secondaryColor,
                                  leading: leading, baseline: nextTop + TextStyle().font.ascender)
        let style = TextStyle(color: isDone ? Self.secondaryColor : .black, isStruckThrough: isDone)
        return draw(text, in: style, leading: leading + boxWidth + LibraryNotePage.listMarkerSpacingPoints, top: nextTop)
    }

    private func drawQuote(_ text: AttributedString) -> CGFloat {
        let height = draw(text, in: TextStyle(color: Self.secondaryColor), leading: 10, top: nextTop)
        fill(CGRect(x: 0, y: nextTop, width: 3, height: height), with: Self.quaternaryColor)
        return height
    }

    private func drawCallout(type: String, title: AttributedString) -> CGFloat {
        // The icon and colors the note itself draws the callout with.
        let appearance = CalloutAppearance(type: type.lowercased())
        let titleColor = LibraryNotePageDrawing.lightColor(appearance.titleColor)
        let style = TextStyle(weight: .semibold, color: titleColor)
        let titleLeading: CGFloat = 10 + 24
        let titleHeight = size(of: title, in: style, width: Self.contentWidth - titleLeading - 10).height
        fill(CGRect(x: 0, y: nextTop, width: Self.contentWidth, height: titleHeight + 14), cornerRadius: 6,
             with: LibraryNotePageDrawing.lightColor(appearance.color).withAlphaComponent(CalloutAppearance.tintOpacity))
        _ = drawSymbol(appearance.systemImage, pointSize: 11, color: titleColor, leading: 10, baseline: nextTop + 7 + style.font.ascender)
        return draw(title, in: style, leading: titleLeading, top: nextTop + 7, trailing: 10) + 14
    }

    private func drawCode(_ code: String) -> CGFloat {
        let style = TextStyle(pointSize: 10, isMonospaced: true)
        let text = AttributedString(code)
        let textHeight = size(of: text, in: style, width: Self.contentWidth - 16).height
        fill(CGRect(x: 0, y: nextTop, width: Self.contentWidth, height: textHeight + 16), cornerRadius: 5, with: PlatformColor(white: 0.95, alpha: 1))
        return draw(text, in: style, leading: 8, top: nextTop + 8, trailing: 8) + 16
    }

    private func drawRule() -> CGFloat {
        fill(CGRect(x: 0, y: nextTop + 3, width: Self.contentWidth, height: 1), with: Self.quaternaryColor)
        return 7
    }

    private func drawPicture() -> CGFloat {
        guard let picture, picture.width > 0, picture.height > 0 else { return 0 }
        let scale = min(Self.contentWidth / CGFloat(picture.width), LibraryNotePage.maximumPictureHeightPoints / CGFloat(picture.height))
        let frame = pageRect(CGRect(x: 0, y: nextTop, width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * scale))
        context.saveGState()
        LibraryNotePageDrawing.roundedPath(frame, cornerRadius: 4).addClip()
        context.interpolationQuality = .high
        LibraryNotePageDrawing.draw(picture, in: frame, of: context)
        context.restoreGState()
        return frame.height
    }

    // MARK: Drawing

    /// Black faded as SwiftUI fades a secondary and a quaternary style on black text.
    private static let secondaryColor = PlatformColor.black.withAlphaComponent(0.5)
    private static let quaternaryColor = PlatformColor.black.withAlphaComponent(0.2)

    /// A place on the page from one inside its margins, counted from the leading one.
    private func pageRect(_ rect: CGRect) -> CGRect {
        let leftEdge = isRightToLeft ? Self.contentWidth - rect.maxX : rect.minX
        return rect.offsetBy(dx: LibraryNotePage.pageMarginPoints + leftEdge - rect.minX, dy: 0)
    }

    private func fill(_ rect: CGRect, cornerRadius: CGFloat = 0, with color: PlatformColor) {
        color.setFill()
        LibraryNotePageDrawing.roundedPath(pageRect(rect), cornerRadius: cornerRadius).fill()
    }

    /// Draws a symbol standing on `baseline`; its width.
    private func drawSymbol(_ systemName: String, pointSize: CGFloat, color: PlatformColor, leading: CGFloat, baseline: CGFloat) -> CGFloat {
        guard let symbol = LibraryNotePageDrawing.Symbol(systemName, pointSize: pointSize, color: color) else { return 0 }
        symbol.draw(in: pageRect(CGRect(origin: CGPoint(x: leading, y: baseline - symbol.heightAboveBaseline), size: symbol.size)))
        return symbol.size.width
    }

    /// Draws wrapped text from `leading` to the content's edge less `trailing`; its height.
    private func draw(_ text: AttributedString, in style: TextStyle, leading: CGFloat, top: CGFloat, trailing: CGFloat = 0) -> CGFloat {
        let width = Self.contentWidth - leading - trailing
        let string = style.attributedString(text)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = isRightToLeft ? .right : .left
        paragraph.baseWritingDirection = isRightToLeft ? .rightToLeft : .leftToRight
        string.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: string.length))
        let height = Self.height(of: string, width: width).height
        let textRect = pageRect(CGRect(x: leading, y: top, width: width, height: height))
        string.draw(with: textRect, options: LibraryNotePageDrawing.textOptions, context: nil)
        return height
    }

    private func size(of text: AttributedString, in style: TextStyle, width: CGFloat) -> CGSize {
        Self.height(of: style.attributedString(text), width: width)
    }

    private static func height(of string: NSAttributedString, width: CGFloat) -> CGSize {
        let bounds = string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: LibraryNotePageDrawing.textOptions,
                                         context: nil)
        return CGSize(width: bounds.width.rounded(.up), height: bounds.height.rounded(.up))
    }

    /// The look of a block's text, before its words' own bold, italic, code and strikethrough.
    private struct TextStyle {
        var pointSize: CGFloat = LibraryNotePage.textPointSize
        var weight: PlatformFont.Weight = .regular
        var color: PlatformColor = .black
        var isStruckThrough = false
        var isMonospaced = false

        var font: PlatformFont { font(for: []) }

        private func font(for intent: InlinePresentationIntent) -> PlatformFont {
            let shownWeight: PlatformFont.Weight = intent.contains(.stronglyEmphasized) && weight < .bold ? .bold : weight
            let font: PlatformFont = isMonospaced || intent.contains(.code) ? .monospacedSystemFont(ofSize: pointSize, weight: shownWeight)
                : .systemFont(ofSize: pointSize, weight: shownWeight)
            return intent.contains(.emphasized) ? LibraryNotePageDrawing.italic(font) : font
        }

        func attributedString(_ text: AttributedString) -> NSMutableAttributedString {
            let string = NSMutableAttributedString()
            for run in text.runs {
                let intent = run.inlinePresentationIntent ?? []
                var attributes: [NSAttributedString.Key: Any] = [.font: font(for: intent), .foregroundColor: color]
                if isStruckThrough || intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                string.append(NSAttributedString(string: String(text[run.range].characters), attributes: attributes))
            }
            return string
        }
    }
}
