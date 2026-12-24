import SwiftUI

// MARK: - Overview
//
// Graphite patch 58: what is drawn behind or over a text at the places of its runs (rounded
// backgrounds, the area that takes taps on links) keeps the text's layout instead of reading it in
// every frame.
//
// SwiftUI gives a text's layout (`Text.LayoutKey`) with an anchor for its place, so whoever reads it
// is updated, and the layout made again, in every frame the text moves in: while a note scrolls or a
// canvas is moved. In its own coordinates a text is laid out the same wherever it is. So the layout is
// read when the text appears and when what it shows, its size or its type changes; once two readings
// agree it is kept, and with nothing asking for the preference SwiftUI makes none. Ending a reading draws
// the text's views once more, so while a text is being resized its reading goes on until the size rests.

/// Draws from the layout of a text, handed over unread by `Text.LayoutKey._delay`.
struct KeptTextLayoutReader<Drawn: View>: View {
  let layouts: _PreferenceValue<Text.LayoutKey>
  let mark: TextFragmentMark
  /// Draws from the layout and its origin, in the text's own coordinates. Without state of its own: it is made
  /// anew when the reading ends.
  @ViewBuilder let drawn: (Text.Layout, CGPoint) -> Drawn

  @State private var keptLayout = KeptTextLayout()
  @Environment(\.font) private var font
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.legibilityWeight) private var legibilityWeight
  @Environment(\.lineSpacing) private var lineSpacing
  @Environment(\.multilineTextAlignment) private var alignment
  @Environment(\.layoutDirection) private var layoutDirection
  @Environment(\.displayScale) private var displayScale

  var body: some View {
    // A new count makes the closures new, so the layout is handed over again.
    let readingCount = keptLayout.readingCount
    GeometryReader { geometry in
      let state = KeptTextLayout.State(
        mark: mark, size: geometry.size, font: font, dynamicTypeSize: dynamicTypeSize, legibilityWeight: legibilityWeight,
        lineSpacing: lineSpacing, alignment: alignment, layoutDirection: layoutDirection, displayScale: displayScale)
      if let placed = keptLayout.placedLayout(for: state) {
        drawn(placed.layout, placed.origin)
          .placedFromTheLeft()
      } else {
        layouts._force { layouts in reading(of: layouts.first, state: state, readingCount: readingCount) }
      }
    }
  }

  @ViewBuilder
  private func reading(of anchoredLayout: Text.LayoutKey.AnchoredLayout?, state: KeptTextLayout.State, readingCount: Int) -> some View {
    if let anchoredLayout {
      GeometryReader { geometry in
        let origin = geometry[anchoredLayout.origin]
        let _ = keptLayout.take(anchoredLayout.layout, at: origin, state: state)
        drawn(anchoredLayout.layout, origin)
      }
      // Graphite patch 64: the layout tells its places from the left, in a text that runs from the right too.
      .placedFromTheLeft()
    }
  }
}

/// What a fragment's text shows: its builder, and how often that has built the text again for other attachment sizes.
struct TextFragmentMark: Equatable {
  let builder: AnyObject
  let buildCount: Int

  static func == (first: TextFragmentMark, second: TextFragmentMark) -> Bool {
    first.builder === second.builder && first.buildCount == second.buildCount
  }
}

@MainActor @Observable final class KeptTextLayout {
  /// All that a text's layout follows from.
  struct State: Equatable {
    let mark: TextFragmentMark
    let size: CGSize
    let font: Font?
    let dynamicTypeSize: DynamicTypeSize
    let legibilityWeight: LegibilityWeight?
    let lineSpacing: CGFloat
    let alignment: TextAlignment
    let layoutDirection: LayoutDirection
    let displayScale: CGFloat
  }

  struct PlacedLayout: Equatable {
    let layout: Text.Layout
    let origin: CGPoint
  }

  /// Counts the readings asked for; observed, so the reader is updated at each.
  private(set) var readingCount = 0
  @ObservationIgnored private var state: State?
  @ObservationIgnored private var lastReading: PlacedLayout?
  /// The reading before the last, from an earlier turn, which the last has to agree with.
  @ObservationIgnored private var earlierReading: PlacedLayout?
  @ObservationIgnored private var readingCountOfState = 0
  @ObservationIgnored private var isKept = false
  @ObservationIgnored private var isEndingReading = false
  @ObservationIgnored private var hasStateChangedWhileWaiting = false
  private static let quietTime = Duration.milliseconds(150)

  func placedLayout(for state: State) -> PlacedLayout? {
    isKept && self.state == state ? lastReading : nil
  }

  /// Called in the view's update, so it changes nothing that is observed; the reading is ended in a later turn.
  func take(_ layout: Text.Layout, at origin: CGPoint, state: State) {
    if self.state != state {
      self.state = state
      earlierReading = nil
      readingCountOfState = 0
      hasStateChangedWhileWaiting = true
    }
    isKept = false
    lastReading = PlacedLayout(layout: layout, origin: origin)
    guard !isEndingReading else { return }
    isEndingReading = true
    Task { await self.endReadingOnceQuiet() }
  }

  /// The first reading of a state ends when the state has rested; the ones that confirm it end at once.
  private func endReadingOnceQuiet() async {
    while readingCountOfState == 0 {
      hasStateChangedWhileWaiting = false
      try? await Task.sleep(for: Self.quietTime)
      if !hasStateChangedWhileWaiting { break }
    }
    endReading()
  }

  /// SwiftUI may hand over the layout of a measuring pass last, so one reading is not trusted (patch 45). The third
  /// is, whether it agrees or not: a text whose readings never agree would be read for ever.
  private func endReading() {
    isEndingReading = false
    readingCountOfState += 1
    isKept = lastReading == earlierReading || readingCountOfState == 3
    earlierReading = lastReading
    readingCount += 1
  }
}
