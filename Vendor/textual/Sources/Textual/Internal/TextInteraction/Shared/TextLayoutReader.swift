#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  // MARK: - Overview
  //
  // Graphite patch 45 (on macOS too since patch 60): `TextLayoutReader` hands a text's layouts to its selection model when they
  // may have changed, and not while the text only moves.
  //
  // SwiftUI gives a text's layouts with an anchor for the place of each, so whoever reads them gets
  // new ones at every frame the text moves in: while a note scrolled, SwiftUI made the layout of every
  // text on screen again in each frame, a table's once per cell. In its own coordinates a text is laid
  // out the same wherever it is. So the layouts are read when the text appears, when its size or its
  // content changes and when a touch or the pointer comes onto it, and the reading then stops
  // (`TextSelectionModel.readsLayouts`): with nothing asking for the preference, SwiftUI makes none.

  struct TextLayoutReader: View {
    let model: TextSelectionModel
    let layouts: _PreferenceValue<Text.LayoutKey>

    var body: some View {
      if model.readsLayouts {
        // A new count makes the closure new, so the layouts are handed over again.
        let readingCount = model.layoutReadingCount
        layouts._force { layouts in
          GeometryReader { geometry in
            handOver(LiveTextLayoutCollection(base: layouts, geometry: geometry), readingCount: readingCount)
          }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
    }

    /// In the view's update rather than in an `onChange`, which runs at most once per frame and misses the later layouts of one.
    private func handOver(_ layoutCollection: LiveTextLayoutCollection, readingCount: Int) -> some View {
      layoutCollection.resolvePlaces()
      model.takeLayouts(layoutCollection)
      return Color.clear
    }
  }
#endif
