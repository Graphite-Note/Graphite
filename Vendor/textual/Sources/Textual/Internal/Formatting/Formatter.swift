import Foundation

// MARK: - Overview
//
// Formatter converts AttributedString to structured block and inline nodes for export to
// plain text and HTML. The transformation happens in three stages.
//
// First, AttributedString runs are grouped by PresentationIntent, merging consecutive runs
// with identical intents into single segments.
//
// Then segments are recursively grouped by their intent component hierarchy, building
// a tree where container nodes have children and leaf nodes hold attributed substrings.
//
// Finally, the block tree is mapped to typed BlockNode and InlineNode enums that represent
// paragraphs, headers, lists, code blocks, tables, and inline formatting.
//
// The result is a semantic document structure suitable for rendering to various formats.

final class Formatter {
  lazy var blockNodes: [BlockNode] = makeBlockNodes()

  private let attributedString: AttributedString
  /// Graphite addition: what is written for each link; its address when nil.
  private let copiedLink: TextCopiedLink.Resolver?

  convenience init(
    _ nsAttributedString: NSAttributedString,
    copiedLink: TextCopiedLink.Resolver? = nil
  ) {
    self.init(
      (try? AttributedString(
        nsAttributedString,
        including: \.textual
      )) ?? .init(),
      copiedLink: copiedLink
    )
  }

  init(_ attributedString: AttributedString, copiedLink: TextCopiedLink.Resolver? = nil) {
    self.attributedString = attributedString
    self.copiedLink = copiedLink
  }
}

// MARK: - Intermediate representation

extension Formatter {
  fileprivate func makeBlockNodes() -> [BlockNode] {
    guard let copiedLink else { return attributedString.blockNodes }
    return attributedString.writingLinks(copiedLink).blockNodes
  }

  enum InlineNode: Hashable {
    case text(String)
    case code(String)
    case strong(children: [InlineNode])
    case emphasized(children: [InlineNode])
    case strikethrough(children: [InlineNode])
    case link(url: URL, children: [InlineNode])
    case noteLink(target: String, children: [InlineNode])
    case lineBreak
    case attachment(AnyAttachment)
  }

  struct ListItem: Hashable {
    let ordinal: Int
    let blocks: [BlockNode]
  }

  struct TableRow: Hashable {
    let cells: [[InlineNode]]
  }

  enum BlockNode: Hashable {
    case paragraph(children: [InlineNode])
    case header(level: Int, children: [InlineNode])
    case orderedList(children: [ListItem])
    case unorderedList(children: [ListItem])
    case codeBlock(languageHint: String?, code: String)
    case blockQuote(children: [BlockNode])
    case table(columns: [PresentationIntent.TableColumn], children: [TableRow])
    case thematicBreak
  }
}

// MARK: - Hierarchical representation

extension Formatter {
  fileprivate struct Block: Equatable {
    struct Container: Equatable {
      let children: [Block]
    }

    struct Leaf: Equatable {
      let attributedString: AttributedSubstring
    }

    enum Kind: Equatable {
      case container(Container)
      case leaf(Leaf)
    }

    let intentType: PresentationIntent.IntentType
    let kind: Kind

    var container: Container? {
      guard case .container(let container) = self.kind else {
        return nil
      }
      return container
    }

    var leaf: Leaf? {
      guard case .leaf(let leaf) = self.kind else {
        return nil
      }
      return leaf
    }
  }
}

extension Formatter {
  fileprivate struct Segment {
    let components: ArraySlice<PresentationIntent.IntentType>
    let intent: PresentationIntent
    var range: Range<AttributedString.Index>

    init(intent: PresentationIntent, range: Range<AttributedString.Index>) {
      self.init(
        components: intent.components[intent.components.startIndex..<intent.components.endIndex],
        intent: intent,
        range: range
      )
    }

    private init(
      components: ArraySlice<PresentationIntent.IntentType>,
      intent: PresentationIntent,
      range: Range<AttributedString.Index>
    ) {
      self.components = components
      self.intent = intent
      self.range = range
    }

    func dropLastComponent() -> Self {
      .init(components: self.components.dropLast(), intent: self.intent, range: self.range)
    }
  }

  fileprivate struct SegmentGrouping {
    let component: PresentationIntent.IntentType
    var segments: [Segment]
  }
}

extension Sequence where Element == Formatter.Segment {
  fileprivate func groupedByLastComponent() -> [Formatter.SegmentGrouping] {
    var groups: [Formatter.SegmentGrouping] = []

    for segment in self {
      guard let component = segment.components.last else {
        continue
      }

      if groups.isEmpty || groups.last?.component != component {
        groups.append(.init(component: component, segments: [segment.dropLastComponent()]))
      } else {
        groups[groups.index(before: groups.endIndex)].segments.append(segment.dropLastComponent())
      }
    }

    return groups
  }
}

// MARK: - AttributedString segmentation

extension AttributedString {
  private func segments() -> [Formatter.Segment] {
    var segments: [Formatter.Segment] = []

    for run in self.runs {
      guard let presentationIntent = run.presentationIntent else {
        continue
      }

      if segments.isEmpty || segments.last?.intent != presentationIntent {
        segments.append(.init(intent: presentationIntent, range: run.range))
      } else {
        let lastIndex = segments.index(before: segments.endIndex)
        let currentRange = segments[lastIndex].range
        segments[lastIndex].range = currentRange.lowerBound..<run.range.upperBound
      }
    }

    if segments.isEmpty {
      segments.append(
        .init(
          intent: .init(.paragraph, identity: 1),
          range: self.startIndex..<self.endIndex
        )
      )
    }

    return segments
  }
}

extension AttributedString {
  fileprivate var blocks: [Formatter.Block] {
    self.segments().groupedByLastComponent()
      .map { .init(segmentGrouping: $0, attributedString: self) }
  }
}

// MARK: - Block tree building

extension Formatter.Block {
  fileprivate init(segmentGrouping: Formatter.SegmentGrouping, attributedString: AttributedString) {
    if let segment = segmentGrouping.segments.first, segment.components.isEmpty {
      self.init(
        intentType: segmentGrouping.component,
        kind: .leaf(
          .init(attributedString: attributedString[segment.range])
        )
      )
    } else {
      self.init(
        intentType: segmentGrouping.component,
        kind: .container(
          .init(
            children: segmentGrouping.segments.groupedByLastComponent().map {
              .init(segmentGrouping: $0, attributedString: attributedString)
            }
          )
        )
      )
    }
  }
}

// MARK: - Block tree to BlockNode conversion

extension Formatter.Block {
  var blockNode: Formatter.BlockNode? {
    switch intentType.kind {
    case .paragraph:
      guard let leaf else {
        return nil
      }
      return .paragraph(children: leaf.inlineNodes)
    case .header(let level):
      guard let leaf else {
        return nil
      }
      return .header(level: level, children: leaf.inlineNodes)
    case .orderedList:
      guard let container else {
        return nil
      }
      return .orderedList(children: container.listItems)
    case .unorderedList:
      guard let container else {
        return nil
      }
      return .unorderedList(children: container.listItems)
    case .codeBlock(let languageHint):
      guard let leaf else {
        return nil
      }
      return .codeBlock(
        languageHint: languageHint,
        code: String(leaf.attributedString.characters[...])
      )
    case .blockQuote:
      guard let container else {
        return nil
      }
      return .blockQuote(children: container.children.compactMap(\.blockNode))
    case .table(let columns):
      guard let container else {
        return nil
      }
      return container.table(columns: columns)
    case .thematicBreak:
      return .thematicBreak
    default:
      return nil
    }
  }
}

extension Formatter.Block.Container {
  var listItems: [Formatter.ListItem] {
    children.compactMap { block in
      guard
        case .listItem(let ordinal) = block.intentType.kind,
        let container = block.container
      else {
        return nil
      }
      return .init(
        ordinal: ordinal,
        blocks: container.children.compactMap(\.blockNode)
      )
    }
  }

  /// Graphite patch 54: every cell in the column its intent names.
  ///
  /// A cell with nothing in it has no text and so no block, and what came after it moved a column to the left. A
  /// selection within one row has only the columns it goes over.
  func table(columns: [PresentationIntent.TableColumn]) -> Formatter.BlockNode {
    let rows = children.compactMap { block -> [Int: [Formatter.InlineNode]]? in
      guard
        block.intentType.kind.isTableRow,
        let container = block.container
      else {
        return nil
      }
      var cells: [Int: [Formatter.InlineNode]] = [:]
      for (position, cell) in container.children.enumerated() {
        guard let leaf = cell.leaf else { continue }
        cells[cell.intentType.kind.tableColumnIndex ?? position, default: []] += leaf.inlineNodes
      }
      return cells
    }
    let namedColumns = rows.flatMap(\.keys)
    let takenColumns =
      rows.count == 1
      ? (namedColumns.min() ?? 0)..<((namedColumns.max() ?? -1) + 1)
      : 0..<max(columns.count, (namedColumns.max() ?? -1) + 1)
    return .table(
      columns: takenColumns.filter(columns.indices.contains).map { column in columns[column] },
      children: rows.map { cells in
        .init(cells: takenColumns.map { column in cells[column] ?? [] })
      }
    )
  }
}

extension Formatter.Block.Leaf {
  var inlineNodes: [Formatter.InlineNode] {
    let pieces = self.attributedString.runs.map { run in
      // Graphite patch 54: a selection that begins inside a formula drawn in pieces takes the formula.
      let beginsText = run.range.lowerBound == self.attributedString.startIndex
      return Formatter.StyledInlineNode(self.attributedString[run.range], beginsText: beginsText)
    }
    return Formatter.StyledInlineNode.joined(pieces[...])
  }
}

extension PresentationIntent.Kind {
  fileprivate var isTableRow: Bool {
    switch self {
    case .tableHeaderRow, .tableRow:
      return true
    default:
      return false
    }
  }

  fileprivate var tableColumnIndex: Int? {
    if case .tableCell(let columnIndex) = self { columnIndex } else { nil }
  }
}

// MARK: - InlineNode construction

extension Formatter {
  /// Graphite patch 55: what a run of text shows, and the styles and the link around it that are still to be written.
  fileprivate struct StyledInlineNode {
    enum Style: Equatable {
      case noteLink(target: String)
      case link(URL)
      case strikethrough
      case emphasized
      case strong
    }

    let node: InlineNode
    /// The outermost first, for a run by itself.
    var styles: [Style]

    init(_ attributedString: AttributedSubstring, beginsText: Bool) {
      let intent = attributedString.inlinePresentationIntent ?? []

      if let attachment = attributedString.textual.attachment {
        node = .attachment(beginsText ? attachment.wholeFormula : attachment)
      } else if intent.contains(.lineBreak) {
        node = .lineBreak
      } else if intent.contains(.softBreak) {
        node = .text(" ")
      } else if intent.contains(.code) {
        node = .code(String(attributedString.characters[...]))
      } else {
        node = .text(String(attributedString.characters[...]))
      }

      styles = []
      if let target = attributedString[CopiedNoteLinkAttribute.self] {
        styles.append(.noteLink(target: target))
      } else if let url = attributedString.link {
        styles.append(.link(url))
      }
      if intent.contains(.strikethrough) { styles.append(.strikethrough) }
      if intent.contains(.emphasized) { styles.append(.emphasized) }
      if intent.contains(.stronglyEmphasized) { styles.append(.strong) }
    }

    /// Graphite patch 55: the runs with each style written once around all the runs it goes over.
    ///
    /// A link or bold text that holds code, a formula or italics is several runs. Each was written by itself, so
    /// one link was copied as several links side by side. The style that goes over the most runs is the outer one.
    static func joined(_ pieces: ArraySlice<Self>) -> [InlineNode] {
      var nodes: [InlineNode] = []
      var remaining = pieces
      while let first = remaining.first {
        var outerStyle: Style?
        var outerPieceCount = 0
        for style in first.styles {
          let pieceCount = remaining.prefix { piece in piece.styles.contains(style) }.count
          if pieceCount > outerPieceCount {
            outerStyle = style
            outerPieceCount = pieceCount
          }
        }
        guard let outerStyle else {
          // Code whose words have attributes of their own, as text read aloud has, is still one piece of code.
          if case .code(let code) = first.node, case .code(let codeBefore)? = nodes.last {
            nodes[nodes.endIndex - 1] = .code(codeBefore + code)
          } else {
            nodes.append(first.node)
          }
          remaining = remaining.dropFirst()
          continue
        }
        let children = joined(
          remaining.prefix(outerPieceCount).map { piece in
            var inner = piece
            inner.styles.removeAll { style in style == outerStyle }
            return inner
          }[...])
        switch outerStyle {
        case .noteLink(let target): nodes.append(.noteLink(target: target, children: children))
        case .link(let url): nodes.append(.link(url: url, children: children))
        case .strikethrough: nodes.append(.strikethrough(children: children))
        case .emphasized: nodes.append(.emphasized(children: children))
        case .strong: nodes.append(.strong(children: children))
        }
        remaining = remaining.dropFirst(outerPieceCount)
      }
      return nodes
    }
  }
}

// MARK: - Links as a host copies them

/// Graphite addition: the note a run links to in the copy.
private enum CopiedNoteLinkAttribute: AttributedStringKey {
  typealias Value = String
  static let name = "Textual.CopiedNoteLink"
}

extension AttributedString {
  /// Graphite addition: the text with each link as ``TextCopiedLink`` says.
  fileprivate func writingLinks(_ copiedLink: TextCopiedLink.Resolver) -> AttributedString {
    var written = AttributedString()
    for (link, range) in runs[\.link] {
      var linkedText = AttributedString(self[range])
      if let link {
        switch copiedLink(link) {
        case .address(let url):
          linkedText.link = url
        case .note(let target):
          linkedText.link = nil
          linkedText[CopiedNoteLinkAttribute.self] = target
        case .unlinked:
          linkedText.link = nil
        case .text(let text):
          var attributes = linkedText.runs.first?.attributes ?? .init()
          attributes.link = nil
          linkedText = AttributedString(text, attributes: attributes)
        }
      }
      written.append(linkedText)
    }
    return written
  }
}

// MARK: - Highest-level conveniences

extension AttributedString {
  fileprivate var blockNodes: [Formatter.BlockNode] {
    self.blocks.compactMap(\.blockNode)
  }
}
