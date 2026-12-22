import SwiftUI

// MARK: - Overview
//
// `TextSelectionInteraction` manages the text selection model lifecycle for multiple `Text` fragments.
//
// Selection is opt-in through the `textSelection` environment value. When enabled, the modifier
// observes text layout changes via `overlayTextLayoutCollection` and passes each layout
// collection to a `TextSelectionModel` (on macOS `PlatformTextLayoutModelUpdater`, on iOS the
// overlay itself, Graphite patch 42). The model is then passed to the platform-specific
// implementation (`PlatformTextSelectionInteraction` on macOS, `UIKitTextInteractionOverlay` on
// iOS), which presents the appropriate selection UI. This separation keeps model management in shared code while platform interactions
// remain independent.

struct TextSelectionInteraction: ViewModifier {
  #if TEXTUAL_ENABLE_TEXT_SELECTION
    @Environment(\.textSelection) private var textSelection
    @Environment(TextSelectionCoordinator.self) private var coordinator: TextSelectionCoordinator?

    @State private var model = TextSelectionModel()
    #if canImport(UIKit)
      // Graphite patch 43: counts the times the text's layouts are read once more (see the overlay).
      @State private var settledReadingCount = 0
    #endif
  #endif

  func body(content: Content) -> some View {
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      if textSelection.allowsSelection {
        #if canImport(UIKit)
          // Graphite patch 42: on the iPad one UIKit view per text takes the selection's touches
          // and hands the text's layouts to the model at every update (`UIKitTextInteractionOverlay`);
          // the frames it leaves to scrollable regions and controls reach the model as they change,
          // read when a touch comes. Upstream, and this patch before, made two UIKit views per text:
          // the overlay, around the frames, and a hidden view for the layouts' update.
          content
            .overlayTextLayoutCollection { [settledReadingCount] layoutCollection in
              UIKitTextInteractionOverlay(
                model: model,
                coordinator: coordinator,
                layoutCollection: layoutCollection,
                settledReadingCount: settledReadingCount,
                readLayoutsOnceMore: { self.settledReadingCount += 1 }
              )
            }
            .onPreferenceChange(OverflowFrameKey.self) { @MainActor [model] frames in
              model.exclusionRects = frames
            }
        #else
          content
            .overlayTextLayoutCollection { layoutCollection in
              // Graphite patch: the layouts reach the model at every update, through a platform
              // view's update, not through `onChange`: SwiftUI runs an `onChange` action at most
              // once per frame, and a text's layouts change several times in the frame it first
              // appears in (each fragment is empty until its text is built).
              PlatformTextLayoutModelUpdater(
                model: model,
                coordinator: coordinator,
                layoutCollection: layoutCollection
              )
            }
            .modifier(PlatformTextSelectionInteraction(model: model))
        #endif
      } else {
        content
      }
    #else
      content
    #endif
  }
}

#if TEXTUAL_ENABLE_TEXT_SELECTION
  extension EnvironmentValues {
    @available(tvOS, unavailable)
    @available(watchOS, unavailable)
    @usableFromInline
    @Entry var textSelection: any TextSelectability.Type = DisabledTextSelectability.self
  }
#endif
