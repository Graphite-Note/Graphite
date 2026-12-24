#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  final class LiveTextLayoutCollection: TextLayoutCollection {
    /// Graphite patch 67: with the texts of big tables' cells that are not drawn, as they are copied too.
    var layouts: [any TextLayout] { textsOfTheView.layouts }

    var drawnLayouts: [any TextLayout] { drawnTexts }

    private lazy var drawnTexts = makeLayouts()
    private lazy var textsOfTheView = TextLayoutsWithBigTables(drawnLayouts: drawnTexts, tableContents: tableContents)

    private let base: Text.LayoutKey.Value
    private let geometry: GeometryProxy
    /// Graphite patch 67: the cells of big tables as they are now. The layouts are read when they are first asked for, and
    /// a table that lost rows in the meantime would answer for fewer texts than a selection made before goes over.
    private let tableContents: TextLayoutsWithBigTables.TableContents

    init(base: Text.LayoutKey.Value, geometry: GeometryProxy) {
      self.base = base
      tableContents = .init(base.lazy.compactMap(\.layout.placeInBigTable).map(\.texts))
      self.geometry = geometry
    }

    /// Graphite patch 45: works out where each layout lies now. The anchors are of the moment they were
    /// read in, so they give a wrong place once the text has moved.
    func resolvePlaces() { _ = layouts }

    func isEqual(to other: any TextLayoutCollection) -> Bool {
      base == (other as? LiveTextLayoutCollection)?.base
    }

    func needsPositionReconciliation(with other: any TextLayoutCollection) -> Bool {
      // Same layouts with different origins do not need position reconciliation
      base.map(\.layout) != (other as? LiveTextLayoutCollection)?.base.map(\.layout)
    }

    func index(of layout: Text.Layout) -> Int? {
      textsOfTheView.index(of: layout) ?? layouts.firstIndex { textLayout in
        (textLayout as? LiveTextLayout)?.base == layout
      }
    }

    private func makeLayouts() -> [LiveTextLayout] {
      base
        // We are only interested in text fragments
        .filter(\.layout.isTextFragment)
        .map { anchoredLayout in
          LiveTextLayout(
            anchoredLayout: anchoredLayout,
            geometry: geometry
          )
        }
    }
  }

  final class LiveTextLayout: TextLayout {
    var attributedString: NSAttributedString {
      joinedAttributedString.joined
    }

    let origin: CGPoint

    private(set) lazy var bounds: CGRect = makeBounds()
    private(set) lazy var lines: [any TextLine] = makeLines()

    let base: Text.Layout

    private lazy var contents = base.materializeContents()
    private lazy var joinedAttributedString = contents.attributedStrings.joined()

    convenience init(
      anchoredLayout: Text.LayoutKey.AnchoredLayout,
      geometry: GeometryProxy
    ) {
      self.init(
        base: anchoredLayout.layout,
        origin: geometry[anchoredLayout.origin]
      )
    }

    init(base: Text.Layout, origin: CGPoint) {
      self.base = base
      self.origin = origin
    }

    private func makeBounds() -> CGRect {
      base.map(\.typographicBounds.rect)
        .reduce(CGRect.null, CGRectUnion)
    }

    private func makeLines() -> [any TextLine] {
      guard contents.attributedStrings.count > 1 else {
        let lineRanges = contents.lineFragments.map { lineFragment in Range(lineFragment.characterRange) }
        return base.enumerated().map { index, line in
          LiveTextLine(base: line, characterRange: (index < lineRanges.count ? lineRanges[index] : nil) ?? 0..<0)
        }
      }

      // Get the offset mappings on the layout strings to maintain object identity
      let (_, characterOffsets) = contents.layoutAttributedStrings.joined()

      return zip(base, contents.lineFragments).compactMap { line, lineFragment in
        guard let offset = characterOffsets[.init(lineFragment.attributedString)] else {
          return nil
        }

        return LiveTextLine(
          base: line,
          offset: offset,
          characterRange: (Range(lineFragment.characterRange) ?? 0..<0).offset(by: offset)
        )
      }
    }
  }

  final class LiveTextLine: TextLine {
    var origin: CGPoint {
      base.origin
    }

    var typographicBounds: CGRect {
      base.typographicBounds.rect
    }

    private(set) lazy var runs: [any TextRun] = makeRuns()

    let base: Text.Layout.Line
    let offset: Int
    /// Graphite patch 53: the characters of the line, for a line without a run. The empty line after a last line break
    /// is of the same text as the line before it, and took the place of that line's first character.
    private let characterRange: Range<Int>

    init(base: Text.Layout.Line, offset: Int = 0, characterRange: Range<Int>) {
      self.base = base
      self.offset = offset
      self.characterRange = characterRange
    }

    private func makeRuns() -> [any TextRun] {
      if base.isEmpty {
        // Return a newline run for empty lines
        return [
          EmptyRun(
            typographicBounds: base.typographicBounds.rect,
            slice: .init(
              typographicBounds: base.typographicBounds.rect,
              characterRange: characterRange
            )
          )
        ]
      } else {
        let runs = base.map { run in
          LiveTextRun(base: run, offset: offset)
        }
        // Graphite patch 53: a selection goes from one place to a later one, so runs and their slices follow the text.
        // SwiftUI gives them from left to right, and in Arabic or Hebrew nothing was selected or copied.
        guard runs.contains(where: { run in run.layoutDirection == .rightToLeft }) else { return runs }
        return runs.sorted { leftRun, rightRun in leftRun.startCharacterIndex < rightRun.startCharacterIndex }
      }
    }
  }

  final class LiveTextRun: TextRun {
    var layoutDirection: LayoutDirection {
      base.layoutDirection
    }

    var typographicBounds: CGRect {
      base.contentBounds
    }

    var url: URL? {
      base.url
    }

    func link(at point: CGPoint) -> (url: URL, frame: CGRect)? {
      base.link(at: point)
    }

    private(set) lazy var slices: [any TextRunSlice] = makeRunSlices()

    let base: Text.Layout.Run
    let offset: Int

    init(base: Text.Layout.Run, offset: Int) {
      self.base = base
      self.offset = offset
    }

    /// Graphite patch 53: the first of its characters in the text.
    var startCharacterIndex: Int { slices.first?.characterRange.lowerBound ?? offset }

    private func makeRunSlices() -> [any TextRunSlice] {
      let slices = zip(base, base.characterRanges).map { slice, characterRange in
        LiveTextRunSlice(
          base: slice,
          characterRange: characterRange.offset(by: offset)
        )
      }
      return layoutDirection == .rightToLeft ? slices.reversed() : slices
    }
  }

  struct EmptyRun: TextRun {
    let layoutDirection: LayoutDirection = .localeBased()
    let typographicBounds: CGRect
    let url: URL? = nil
    let slice: EmptyRunSlice

    var slices: [any TextRunSlice] {
      [slice]
    }
  }

  final class LiveTextRunSlice: TextRunSlice {
    var typographicBounds: CGRect {
      // An attachment is one slice of its run, and the slice's bounds are its placeholder's.
      base.run.attachment == nil ? base.typographicBounds.rect : base.run.contentBounds
    }

    let characterRange: Range<Int>
    let base: Text.Layout.RunSlice

    init(base: Text.Layout.RunSlice, characterRange: Range<Int>) {
      self.base = base
      self.characterRange = characterRange
    }
  }

  struct EmptyRunSlice: TextRunSlice {
    let typographicBounds: CGRect
    let characterRange: Range<Int>
  }
#endif
