/**
 * File: TableCellMeasurement.swift
 * --------------------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 67: the sizes of a big table's cells, told without a view for each.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI

// MARK: - Overview
//
// The columns of a table are as wide as their widest cells, and its rows as high as their highest, so
// a table has to know the size of every cell also when it draws few of them (`TableRowsOnDemand`).
//
// The texts are the ones the cells draw, measured by SwiftUI itself: a canvas inside the table cell
// style, so in the font and spacing the style gives a cell, resolves each text and asks its size. That
// takes a small part of the time a view for each cell does. What the style adds around a text, its
// padding, is told by a cell of a known size.

extension StructuredText {
  /// What a cell's text was measured to be. Cells that read the same share one.
  @MainActor final class TableCellMeasurement {
    enum Content: Hashable {
      /// Text in the cell's own font, without a link, a style or an attachment.
      case plain(String)
      case styled(AttributedString)
    }

    let content: Content
    /// Whether the text has attachments that take less room when offered less, as pictures do.
    let fitsAttachmentsToColumn: Bool
    /// The text on one line, its attachments at their full size.
    fileprivate(set) var sizeOnOneLine = CGSize.zero
    /// The least width the text wraps to without breaking a word.
    fileprivate(set) var narrowestWidth: CGFloat?
    /// The heights the text was found to take in the widths last asked for.
    private var heights: [(width: CGFloat, height: CGFloat)] = []
    private static let mostWidthsRemembered = 4

    init(content: Content, fitsAttachmentsToColumn: Bool) {
      self.content = content
      self.fitsAttachmentsToColumn = fitsAttachmentsToColumn
    }

    /// The height of the text in `width`; nil where it has yet to be measured.
    func height(in width: CGFloat) -> CGFloat? {
      if sizeOnOneLine.width <= width { return sizeOnOneLine.height }
      return heights.first { known in known.width == width }?.height
    }

    func takeNarrowestWidth(ofWords words: some Sequence<TableCellMeasurement>) {
      narrowestWidth = words.map(\.sizeOnOneLine.width).max()
    }

    fileprivate var isLoneLineBreak: Bool {
      switch content {
      case .plain(let string): string.count == 1 && string.contains(where: \.isNewline)
      case .styled(let string): string.characters.count == 1 && string.hasLineBreaks
      }
    }

    fileprivate func remember(height: CGFloat, in width: CGFloat) {
      if heights.count == Self.mostWidthsRemembered { heights.removeFirst() }
      heights.append((width, height))
    }
  }

  /// Measures the texts of cells in the environment and the style of a table.
  @MainActor struct TableCellMeasurer {
    enum Question {
      case sizeOnOneLine
      case narrowestWidth
      case height(width: CGFloat)
    }

    let style: any TableCellStyle
    let environment: EnvironmentValues

    /// What the style adds to the size of a cell's content.
    func room(aroundCellsInHeader isInHeader: Bool) -> CGSize {
      let content = CGSize(width: 100, height: 100)
      let sizes = MeasuredSizes()
      render(isInHeader: isInHeader, sizes: sizes) { Color.clear.frame(width: content.width, height: content.height) }
      guard let size = sizes.sizes.first else { return .zero }
      return CGSize(width: max(size.width - content.width, 0), height: max(size.height - content.height, 0))
    }

    /// Asks `question` of the cells that do not know its answer yet. False when they could not be measured.
    func answer(_ question: Question, for cells: [TableCellMeasurement], inHeader isInHeader: Bool) -> Bool {
      guard !cells.isEmpty else { return true }
      let sizes = MeasuredSizes()
      render(isInHeader: isInHeader, sizes: nil) {
        MeasuringCanvas(question: question, cells: cells, sizes: sizes)
      }
      guard sizes.sizes.count == cells.count else { return false }
      let scale = max(environment.displayScale, 1)
      for (cell, exactSize) in zip(cells, sizes.sizes) {
        // Rounded up to pixels, as the view of a text is.
        let size = CGSize(width: (exactSize.width * scale).rounded(.up) / scale, height: (exactSize.height * scale).rounded(.up) / scale)
        switch question {
        case .sizeOnOneLine: cell.sizeOnOneLine = size
        case .narrowestWidth: cell.narrowestWidth = min(size.width, cell.sizeOnOneLine.width)
        case .height(let width): cell.remember(height: size.height, in: width)
        }
      }
      // A view gives a line break alone another height than a canvas does.
      if case .sizeOnOneLine = question, case let loneLineBreaks = cells.filter(\.isLoneLineBreak), !loneLineBreaks.isEmpty {
        let room = room(aroundCellsInHeader: isInHeader), sizes = MeasuredSizes()
        render(isInHeader: isInHeader, sizes: sizes) {
          TextFragment(AttributedString("\u{2028}")).modifier(FiniteTextWidth(isNeeded: true))
        }
        for size in sizes.sizes {
          for cell in loneLineBreaks { cell.sizeOnOneLine.height = max(size.height - room.height, 0) }
        }
      }
      return true
    }

    private func render(isInHeader: Bool, sizes: MeasuredSizes?, @ViewBuilder label: () -> some View) {
      // A row no table has, so a style that treats one cell apart, as the one being edited, does not take this for it.
      let configuration = TableCellStyleConfiguration(
        label: .init(label()), indentationLevel: 0, row: isInHeader ? 0 : Int.max, column: Int.max
      )
      let cell = AnyView(style.resolve(configuration: configuration))
      let renderer = ImageRenderer(content: SizeReader(sizes: sizes) { cell }.environment(\.self, environment))
      renderer.scale = environment.displayScale
      renderer.render { _, draw in
        // Drawing is what asks a canvas for its content; one pixel is enough.
        let context = CGContext(
          data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        if let context { draw(context) }
      }
    }
  }

  @MainActor fileprivate final class MeasuredSizes {
    var sizes: [CGSize] = []
  }

  /// Tells the size its content takes when offered none.
  fileprivate struct SizeReader: Layout {
    let sizes: MeasuredSizes?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      let size = subviews.first?.sizeThatFits(.unspecified) ?? .zero
      if let sizes { MainActor.assumeIsolated { sizes.sizes = [size] } }
      return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
      subviews.first?.place(at: bounds.origin, proposal: .unspecified)
    }
  }

  fileprivate struct MeasuringCanvas: View {
    @Environment(\.inlineStyle) private var inlineStyle
    @Environment(\.textEnvironment) private var textEnvironment

    let question: TableCellMeasurer.Question
    let cells: [TableCellMeasurement]
    let sizes: MeasuredSizes

    var body: some View {
      Canvas(rendersAsynchronously: false) { context, _ in
        MainActor.assumeIsolated {
          sizes.sizes = cells.map { cell in
            context.resolve(text(of: cell.content)).measure(in: CGSize(width: offeredWidth, height: .infinity))
          }
        }
      }
      .frame(width: 1, height: 1)
    }

    private var offeredWidth: CGFloat {
      if case .height(let width) = question { width } else { .infinity }
    }

    private func text(of content: TableCellMeasurement.Content) -> Text {
      var attributedString: AttributedString
      switch (content, question) {
      case (.plain(let string), .sizeOnOneLine), (.plain(let string), .height):
        return Text(verbatim: string)
      case (.plain(let string), .narrowestWidth):
        attributedString = AttributedString(string)
      case (.styled(let string), _):
        attributedString = WithInlineStyle<EmptyView>.styled(string, style: inlineStyle, in: textEnvironment)
        // A canvas gives a text with a link another height than a view does where a tall formula stands beside it.
        attributedString.link = nil
      }
      switch question {
      case .sizeOnOneLine:
        return Text(attributedString: attributedString, attachmentProposal: .unspecified, in: textEnvironment)
      case .narrowestWidth:
        return Text(
          attributedString: attributedString.breakingAfterEveryWord(), attachmentProposal: .narrowestWidth, in: textEnvironment
        )
      case .height(let width):
        // Whole points, as a cell offers them to its attachments.
        return Text(
          attributedString: attributedString,
          attachmentProposal: ProposedViewSize(width: width.rounded(.down), height: nil), in: textEnvironment
        )
      }
    }
  }
}
