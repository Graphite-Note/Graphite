import SwiftUI

extension StructuredText {
  struct TableCell: View {
    @Environment(\.tableCellStyle) private var tableCellStyle

    // Graphite patch: the width the column leaves for the cell's content, which its images
    // fit. Only a cell with such attachments follows it.
    @State private var contentWidth: CGFloat?

    private let content: AttributedSubstring
    private let identifier: TableCell.Identifier
    private let alignment: HorizontalAlignment
    /// Graphite patch 64: the directions the cell and its table run in; nil where none is decided.
    private let direction: LayoutDirection?
    private let tableDirection: LayoutDirection?
    private let fitsAttachmentsToColumn: Bool
    /// Graphite patch 67: where the cell is in a table that makes its rows on demand; nil in one that has all its cells.
    private let placeInBigTable: TablePlaceAttribute?

    init(
      _ content: AttributedSubstring,
      row: Int,
      column: Int,
      alignment: HorizontalAlignment,
      direction: LayoutDirection?,
      tableDirection: LayoutDirection?,
      fitsAttachmentsToColumn: Bool,
      placeInBigTable: TablePlaceAttribute? = nil,
      firstContentWidth: CGFloat? = nil
    ) {
      self.content = content
      self.identifier = .init(row: row, column: column)
      // Graphite patch 64: a column set to the right (`---:`) is at the right also where that is the side a cell starts from.
      self.alignment = alignment == .trailing && direction == .rightToLeft ? .leading : alignment
      self.direction = direction
      self.tableDirection = tableDirection
      self.fitsAttachmentsToColumn = fitsAttachmentsToColumn
      self.placeInBigTable = placeInBigTable
      _contentWidth = State(initialValue: firstContentWidth)
    }

    var body: some View {
      let configuration = TableCellStyleConfiguration(
        label: .init(label.blockDirection(direction, inside: tableDirection, fillsWidth: false)),
        indentationLevel: indentationLevel,
        row: identifier.row,
        column: identifier.column
      )
      let resolvedStyle = tableCellStyle.resolve(configuration: configuration)

      if let placeInBigTable {
        AnyView(resolvedStyle.environment(\.placeInBigTable, placeInBigTable))
      } else {
        AnyView(
          resolvedStyle.anchorPreference(key: BoundsKey.self, value: .bounds) { anchor in
            Bounds(cells: [identifier: anchor])
          }
        )
      }
    }

    // Graphite patch: the content fills its column, where `Grid` aligned a cell of the
    // content's own width; the column's width is then the width attachments fit.
    @ViewBuilder
    private var label: some View {
      let text = WithInlineStyle(AttributedString(content)) {
        TextFragment($0)
      }
      .modifier(FiniteTextWidth(isNeeded: content.hasLineBreaks))
      .environment(\.attachmentContainerWidth, fitsAttachmentsToColumn ? contentWidth : nil)

      if fitsAttachmentsToColumn {
        // The width its images fit is the width the column offers, never the width of the
        // images themselves: a flexible frame takes the width of content wider than offered,
        // so an image a point wider than its column made the column's width that of the
        // image, which fitted the image to it, and the two took turns for good (HUNT-360).
        ColumnWidthFrame(alignment: alignment) { text }
          .onGeometryChange(for: CGFloat.self) { geometry in
            // Whole points: text as wide as an attachment is rounded up to whole pixels,
            // which would make it wider than a column that ends between two of them.
            geometry.size.width.rounded(.down)
          } action: { newWidth in
            contentWidth = newWidth
          }
      } else {
        text.frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
      }
    }

    private var indentationLevel: Int {
      content.presentationIntent?.indentationLevel ?? 0
    }
  }

  /// Graphite patch 64: SwiftUI tells the greatest number there is as the width of a right-to-left text with an empty
  /// line that is offered no width, as a cell with `<br>` alone, and a table that wide ended the app. The text says how
  /// wide it is once it is offered a width, except where it has nothing but empty lines and takes all of it.
  struct FiniteTextWidth: ViewModifier {
    let isNeeded: Bool

    func body(content: Content) -> some View {
      if isNeeded { FiniteWidthLayout { content } } else { content }
    }

    private struct FiniteWidthLayout: Layout {
      /// Wider than a line of any cell.
      private static let wideWidth: CGFloat = 100_000

      func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let size = text.sizeThatFits(proposal)
        guard size.width > Self.wideWidth else { return size }
        let wideSize = text.sizeThatFits(ProposedViewSize(width: Self.wideWidth, height: proposal.height))
        return CGSize(width: wideSize.width < Self.wideWidth ? wideSize.width : 0, height: wideSize.height)
      }

      func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
      }
    }
  }

  /// Graphite patch: as wide as it is offered, whatever its content's width, with the content
  /// aligned in it; as wide as its content when offered no width.
  struct ColumnWidthFrame: Layout {
    let alignment: HorizontalAlignment

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      let contentSize = subviews.first?.sizeThatFits(proposal) ?? .zero
      let width = proposal.width.flatMap { width in width.isFinite ? width : nil } ?? contentSize.width
      return CGSize(width: width, height: contentSize.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
      guard let content = subviews.first else { return }
      let contentProposal = ProposedViewSize(width: bounds.width, height: proposal.height)
      let contentWidth = content.sizeThatFits(contentProposal).width
      let spareWidth = bounds.width - contentWidth
      let contentMinX: CGFloat
      switch alignment {
      case .center: contentMinX = bounds.minX + spareWidth / 2
      case .trailing: contentMinX = bounds.minX + spareWidth
      default: contentMinX = bounds.minX
      }
      content.place(at: CGPoint(x: contentMinX, y: bounds.midY), anchor: .leading, proposal: contentProposal)
    }
  }
}

extension StructuredText.TableCell {
  struct Identifier: Hashable {
    let row: Int
    let column: Int
  }

  /// Graphite patch 67: where the cells of a table are. Each cell of a small table tells its own place; one that makes
  /// its rows on demand tells its own, and `TableTexts` knows where its cells lie in it.
  struct Bounds {
    struct WholeTable {
      let bounds: Anchor<CGRect>
      let texts: StructuredText.TableTexts
      /// The rows around the visible part, which have views.
      let drawnRows: Range<Int>
      /// Makes the value another one when the cells change.
      let revision: Int
      let runsRightToLeft: Bool
      /// The places are rounded to pixels, as SwiftUI rounds those of a small table's cells.
      let displayScale: CGFloat
    }

    var cells: [Identifier: Anchor<CGRect>] = [:]
    var wholeTable: WholeTable?
  }

  struct BoundsKey: PreferenceKey {
    static var defaultValue: Bounds { Bounds() }

    static func reduce(value: inout Bounds, nextValue: () -> Bounds) {
      let next = nextValue()
      value.cells.merge(next.cells, uniquingKeysWith: { $1 })
      value.wholeTable = next.wholeTable ?? value.wholeTable
    }
  }
}

extension StructuredText.TableCell {
  struct Spacing: Sendable, Hashable {
    let horizontal: CGFloat?
    let vertical: CGFloat?

    init(horizontal: CGFloat? = nil, vertical: CGFloat? = nil) {
      self.horizontal = horizontal
      self.vertical = vertical
    }
  }

  struct SpacingKey: PreferenceKey {
    static let defaultValue = Spacing()

    static func reduce(value: inout Spacing, nextValue: () -> Spacing) {
      value = nextValue()
    }
  }
}
