import SwiftUI

// MARK: - Overview
//
// `TextSelectionInteraction` manages the text selection model lifecycle for multiple `Text` fragments.
//
// Selection is opt-in through the `textSelection` environment value. When enabled, the modifier
// hands the text's layouts to a `TextSelectionModel` when they may have changed (`TextLayoutReader`,
// Graphite patches 45 and 60). The model is then passed to the platform-specific implementation
// (`AppKitTextSelectionInteraction` on macOS, `UIKitTextInteractionOverlay` on iOS), which presents
// the appropriate selection UI. This separation keeps model management in shared code while platform
// interactions remain independent.

struct TextSelectionInteraction: ViewModifier {
  /// Graphite patch 45: what the text shows. Its layouts are read again when this changes.
  let contentMark: AnyHashable

  #if TEXTUAL_ENABLE_TEXT_SELECTION
    @Environment(\.textSelection) private var textSelection
    @Environment(TextSelectionCoordinator.self) private var coordinator: TextSelectionCoordinator?

    @State private var model = TextSelectionModel()
  #endif

  func body(content: Content) -> some View {
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      if textSelection.allowsSelection {
        // Graphite patch 42 (on macOS 60): one platform view per text takes the selection's touches
        // and clicks; the frames it leaves to scrollable regions and controls reach the model as they
        // change, read when a touch or a click comes. Upstream made two platform views per text: the
        // overlay, around the frames, and a hidden view for the layouts' update.
        // Graphite patch 45: the text's layouts reach the model through `TextLayoutReader`, which
        // reads them only when they may have changed. `_delay` hands over the preference unread, so
        // the text itself keeps its place in the view tree whether it is read or not.
        Text.LayoutKey._delay { layouts in
          interactive(content)
            .overlay { TextLayoutReader(model: model, layouts: layouts) }
        }
        .onPreferenceChange(OverflowFrameKey.self) { @MainActor [model] frames in
          model.exclusionRects = frames
        }
      } else {
        content
      }
    #else
      content
    #endif
  }

  #if TEXTUAL_ENABLE_TEXT_SELECTION
    private func interactive(_ content: Content) -> some View {
      #if canImport(UIKit)
        content.environment(\.textSelectionModel, model).overlay {
          UIKitTextInteractionOverlay(model: model, coordinator: coordinator, contentMark: contentMark)
        }
      #else
        content.environment(\.textSelectionModel, model)
          .modifier(AppKitTextSelectionInteraction(model: model, coordinator: coordinator, contentMark: contentMark))
      #endif
    }
  #endif
}

#if TEXTUAL_ENABLE_TEXT_SELECTION
  extension EnvironmentValues {
    @available(tvOS, unavailable)
    @available(watchOS, unavailable)
    @usableFromInline
    @Entry var textSelection: any TextSelectability.Type = DisabledTextSelectability.self

    /// Graphite patch 67 (on macOS too since patch 60): the selection of the text around, which a big table asks to read
    /// the texts again when other rows of it are drawn.
    @Entry var textSelectionModel: TextSelectionModel? = nil
  }
#endif
