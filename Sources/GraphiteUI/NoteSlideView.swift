/**
 * File: NoteSlideView.swift
 * -------------------------
 * Layer: UI
 * Description: One slide of a presented note, drawn by the reading view's blocks on the presentation's canvas,
 *              centred, drawn smaller or shown a part at a time when taller than the canvas, and scaled to the
 *              space it is given.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// A slide scaled to fit the space it is given, keeping the canvas's shape, with bars of the slide's background
/// around it where the space has another shape. The layout inside is the canvas's whatever the size, so the same
/// slide on the device and on an external display has its words in the same places.
struct NoteSlideView: View {
    let content: PresentedSlideContent?
    let root: URL
    /// Whether the note's vault is set to "Right-to-left".
    var runsFromRightToLeft = false
    var canvasShape = SlideCanvasShape.widescreen
    /// Which slide of the presentation `content` is: a slide as tall as the one before it is recorded too.
    var slideIndex = 0
    /// The part of a slide taller than its canvas that is shown (`SlideParts`).
    var part = 0
    /// Counts the moves between parts, each of which glides.
    var partMoveCount = 0
    /// Told how the slide's blocks fit its canvas, once they are laid out and whenever that changes.
    var recordParts: ((SlideParts) -> Void)?
    @Environment(\.noteTheme) private var theme

    var body: some View {
        GeometryReader { geometry in
            let canvasSize = canvasShape.canvasSize(in: geometry.size)
            let scale = Self.scale(fitting: canvasSize, in: geometry.size)
            NoteSlideCanvas(content: content, root: root, runsFromRightToLeft: runsFromRightToLeft, canvasSize: canvasSize, slideIndex: slideIndex, part: part,
                            partMoveCount: partMoveCount, recordParts: recordParts)
                .frame(width: canvasSize.width, height: canvasSize.height)
                .scaleEffect(scale)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .background { NoteSlideBackground(theme: theme) }
    }

    /// The scale that fits `canvasSize` inside `space` whole, keeping its shape.
    static func scale(fitting canvasSize: CGSize, in space: CGSize) -> CGFloat {
        guard canvasSize.width > 0, canvasSize.height > 0, space.width > 0, space.height > 0 else { return 1 }
        return min(space.width / canvasSize.width, space.height / canvasSize.height)
    }

    /// Where the canvas is drawn inside `space`, in the space's coordinates: what the Pencil's marks are placed by.
    static func canvasFrame(in space: CGSize, shape: SlideCanvasShape = .widescreen) -> CGRect {
        let canvasSize = shape.canvasSize(in: space)
        let scale = scale(fitting: canvasSize, in: space)
        let size = CGSize(width: canvasSize.width * scale, height: canvasSize.height * scale)
        return CGRect(x: (space.width - size.width) / 2, y: (space.height - size.height) / 2, width: size.width, height: size.height)
    }
}

/// The slide's background: the vault theme's, or the window's.
private struct NoteSlideBackground: View {
    let theme: NoteThemeStyle?

    var body: some View {
        if let background = theme?.background { Color(background) } else { windowBackground }
    }

    private var windowBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemBackground)
        #else
        Color(nsColor: .textBackgroundColor)
        #endif
    }
}

/// The slide at the canvas's size: its blocks in a column inside the margins, centred, drawn smaller when a
/// little taller than the column and shown at full size a part at a time when taller still, so nothing scrolls
/// during a talk and no text is too small to read (decision 3, `SlideParts`).
struct NoteSlideCanvas: View {
    let content: PresentedSlideContent?
    let root: URL
    var runsFromRightToLeft = false
    var canvasSize = NotePresentation.canvasSize
    var slideIndex = 0
    /// The part of the blocks shown when they take more than one.
    var part = 0
    var partMoveCount = 0
    var recordParts: ((SlideParts) -> Void)?
    /// The height of the blocks at full size, measured as they are laid out.
    @State private var contentHeight: CGFloat = 0

    static let horizontalMargin: CGFloat = 72
    static let verticalMargin: CGFloat = 48
    static var columnHeight: CGFloat { NotePresentation.canvasSize.height - 2 * verticalMargin }
    /// The gap between blocks, the reading view's at the slide's text size.
    static let blockSpacing: CGFloat = 18
    /// The height over which a part fades out where the slide goes on above or below it.
    static let continuationFadeHeight: CGFloat = 28

    private var columnWidth: CGFloat { canvasSize.width - 2 * Self.horizontalMargin }
    private var columnHeight: CGFloat { canvasSize.height - 2 * Self.verticalMargin }

    var body: some View {
        ZStack {
            switch content {
            case .built(let blocks):
                blocksColumn(blocks)
            case .failed:
                Text("This slide could not be drawn.").font(.system(size: NotePresentation.slideTextSize)).foregroundStyle(.secondary)
            case .building, nil:
                ProgressView()
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .clipped()
        // A slide is a canvas of its own size, scaled to the screen: its headings are not the phone's smaller ones.
        .environment(\.headingGrowth, .full)
    }

    private func blocksColumn(_ blocks: [RenderedBlock]) -> some View {
        let parts = SlideParts(contentHeight: contentHeight, columnHeight: columnHeight)
        let shownPart = min(max(part, 0), parts.count - 1)
        let isInParts = parts.count > 1
        return VStack(alignment: .leading, spacing: Self.blockSpacing) {
            ForEach(blocks) { block in
                SlideBlock(columnWidth: columnWidth) {
                    ReadingBlocksView(blocks: [block], root: root, textSize: NotePresentation.slideTextSize,
                                      navigate: { _, _ in }, scrollToHeading: { _ in }, openPDF: { _, _ in }, updateProperties: nil)
                }
                // The blocks of every slide are numbered from the first: without it, a PDF page showed the last slide's until it was read.
                .id(slideIndex)
            }
        }
        .laidOutFromTheRight(runsFromRightToLeft)
        .frame(width: columnWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in contentHeight = height }
        .scaleEffect(parts.scale, anchor: runsFromRightToLeft ? .trailing : .leading)
        .offset(y: -parts.offset(ofPart: shownPart) * parts.scale)
        .frame(width: columnWidth, height: columnHeight, alignment: isInParts ? .top : .center)
        .mask {
            SlideContinuationFade(fadesTop: isInParts && shownPart > 0, fadesBottom: isInParts && shownPart < parts.count - 1,
                                  fadeHeight: Self.continuationFadeHeight)
        }
        // A tall slide's next part glides up; the Mac and Reduce Motion show it at once.
        .animation(GraphiteMotion.commandAnimation(for: .surface), value: partMoveCount)
        .slideEnvironment(columnWidth: columnWidth, columnHeight: columnHeight)
        .onChange(of: LaidOutSlide(slideIndex: slideIndex, parts: parts, isRecorded: recordParts != nil), initial: true) { _, laidOutSlide in
            if contentHeight > 0 { recordParts?(laidOutSlide.parts) }
        }
    }

    /// What is recorded: how one slide fits, so the same fit of the next slide is news.
    private struct LaidOutSlide: Equatable {
        let slideIndex: Int
        let parts: SlideParts
        /// A slide drawn beside the shown one records nothing until it is the one shown.
        let isRecorded: Bool
    }
}

/// A block of a slide, drawn smaller where it cannot narrow to the column, as a table of many columns: nothing scrolls
/// during a talk, so what ran past the slide's edge could not be seen. Export to PDF draws such a block the same way.
private struct SlideBlock<Content: View>: View {
    let columnWidth: CGFloat
    @ViewBuilder let content: () -> Content
    /// The block's size at full size, measured as it is laid out.
    @State private var size: CGSize = .zero

    private var scale: CGFloat { size.width > columnWidth + ColumnWidthFrame.widthTolerance ? columnWidth / size.width : 1 }

    var body: some View {
        ColumnWidthFrame(columnWidth: columnWidth) { content() }
            .onGeometryChange(for: CGSize.self) { geometry in geometry.size } action: { measuredSize in size = measuredSize }
            .scaleEffect(scale, anchor: .top)
            .frame(width: columnWidth, height: scale < 1 ? size.height * scale : nil, alignment: scale < 1 ? .top : .topLeading)
    }
}

/// The mask of a part of a slide: opaque, fading out at an edge where the slide goes on, so the cut line reads
/// as more to come rather than as the end.
private struct SlideContinuationFade: View {
    let fadesTop: Bool
    let fadesBottom: Bool
    let fadeHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            if fadesTop { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: fadeHeight) }
            Rectangle().fill(.black)
            if fadesBottom { LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: fadeHeight) }
        }
    }
}

extension View {
    /// The environment a slide's blocks are drawn in: drawn rather than selectable, with nothing that scrolls
    /// (code and wide tables wrap), diagrams as shapes that stay sharp at any scale, web frames as boxes, and no picture
    /// higher than the slide, which showed a photo held upright in pieces.
    func slideEnvironment(columnWidth: CGFloat, columnHeight: CGFloat) -> some View {
        self
            .environment(\.readingIsPrinted, true)
            .environment(\.webFramePresentation, .printed)
            .environment(\.embeddedImageColumnWidth, columnWidth)
            .environment(\.embeddedImageMaximumHeight, columnHeight)
    }
}
