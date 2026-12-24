#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  protocol TextLayoutCollection {
    var layouts: [any TextLayout] { get }
    /// Graphite patch 67: the layouts that are drawn: all, but for a big table's cells out of sight.
    var drawnLayouts: [any TextLayout] { get }

    func isEqual(to other: any TextLayoutCollection) -> Bool
    func needsPositionReconciliation(with other: any TextLayoutCollection) -> Bool
    func index(of layout: Text.Layout) -> Int?
  }

  extension TextLayoutCollection {
    var drawnLayouts: [any TextLayout] { layouts }
  }

  struct AnyTextLayoutCollection: TextLayoutCollection, Equatable {
    private let base: any TextLayoutCollection

    init(_ base: any TextLayoutCollection) {
      self.base = base
    }

    var layouts: [any TextLayout] {
      base.layouts
    }

    var drawnLayouts: [any TextLayout] {
      base.drawnLayouts
    }

    func isEqual(to other: any TextLayoutCollection) -> Bool {
      base.isEqual(to: other)
    }

    func needsPositionReconciliation(with other: any TextLayoutCollection) -> Bool {
      base.needsPositionReconciliation(with: other)
    }

    func index(of layout: Text.Layout) -> Int? {
      base.index(of: layout)
    }

    static func == (lhs: AnyTextLayoutCollection, rhs: AnyTextLayoutCollection) -> Bool {
      lhs.isEqual(to: rhs.base)
    }
  }

  protocol TextLayout {
    var attributedString: NSAttributedString { get }
    var origin: CGPoint { get }
    var bounds: CGRect { get }
    var lines: [any TextLine] { get }
  }

  extension TextLayout {
    var frame: CGRect {
      bounds.offsetBy(dx: origin.x, dy: origin.y)
    }

    var runs: [any TextRun] {
      lines.flatMap(\.runs)
    }
  }

  protocol TextLine {
    var origin: CGPoint { get }
    var typographicBounds: CGRect { get }
    var runs: [any TextRun] { get }
  }

  protocol TextRun {
    var layoutDirection: LayoutDirection { get }
    var typographicBounds: CGRect { get }
    var url: URL? { get }
    /// Graphite patch: the link at `point` of the run and its frame, in the layout's coordinates.
    func link(at point: CGPoint) -> (url: URL, frame: CGRect)?
    var slices: [any TextRunSlice] { get }
  }

  extension TextRun {
    func link(at _: CGPoint) -> (url: URL, frame: CGRect)? {
      url.map { url in (url, typographicBounds) }
    }
  }

  protocol TextRunSlice {
    var typographicBounds: CGRect { get }
    var characterRange: Range<Int> { get }
  }

#endif
