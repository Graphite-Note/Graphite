import SwiftUI

// MARK: - Overview
//
// `TextSelectionBackground` draws selection highlights behind a `Text` fragment.
//
// The platform selection interaction stores a `TextSelectionModel` in the environment at fragment
// scope. This modifier reads the fragment’s anchored `Text.Layout` and forwards it to the AppKit
// selection view so it can convert the current selected range into highlight rectangles.
//
// Graphite patch 60: a fragment reads its layout only while text of its model, or every text
// of its group (patch 49), is selected. SwiftUI
// makes the layout of a text again for its readers in every frame the text moves in (patch 45), and
// upstream every fragment was one, with nothing selected too.

struct TextSelectionBackground: ViewModifier {
  func body(content: Content) -> some View {
    #if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(AppKit) && !targetEnvironment(macCatalyst)
      Text.LayoutKey._delay { layouts in
        content.background { SelectedTextLayoutReader(layouts: layouts) }
      }
    #else
      content
    #endif
  }
}

#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(AppKit) && !targetEnvironment(macCatalyst)
  private struct SelectedTextLayoutReader: View {
    @Environment(TextSelectionModel.self) private var textSelectionModel: TextSelectionModel?
    @Environment(TextSelectionCoordinator.self) private var coordinator: TextSelectionCoordinator?

    let layouts: _PreferenceValue<Text.LayoutKey>

    var body: some View {
      if textSelectionModel?.selectedRange != nil || coordinator?.selectsAllTexts == true {
        layouts._force { layouts in selection(in: layouts.first) }
      }
    }

    @ViewBuilder private func selection(in anchoredLayout: Text.LayoutKey.AnchoredLayout?) -> some View {
      if let anchoredLayout {
        GeometryReader { geometry in
          AppKitTextSelectionView(layout: anchoredLayout.layout, origin: geometry[anchoredLayout.origin])
        }
        .placedFromTheLeft()
      }
    }
  }
#endif
