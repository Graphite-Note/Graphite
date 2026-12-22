#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
  import SwiftUI

  // MARK: - Overview
  //
  // `UIKitTextInteractionOverlay` bridges the shared `TextSelectionModel` into a `UIView`.
  //
  // The view hosts a `UITextInteraction` configured for selection and implements the `UITextInput`
  // surface that UIKit uses for selection behavior. It leaves the model's exclusion rectangles
  // out of hit-testing, so embedded scrollable regions (like code blocks) receive their touches.
  //
  // Graphite patch 42: the overlay also hands the text's latest layout collection to the model.
  // SwiftUI calls a representable's `updateUIView` at every update with the latest values, so the
  // model always holds the layouts on screen; an `onChange` action runs at most once per frame
  // and misses the later changes of a frame. Until this patch a hidden view of its own
  // (`UIKitTextLayoutModelUpdater`) did it beside the overlay: two UIKit views for every text.
  //
  // Graphite patch 43: when a picture in the text arrives, SwiftUI may hand over the layout of a
  // measuring pass last (one cut line, 41 points wide) and not the one on screen, until something
  // else changes. So a text laid out differently after it appeared is read once more on the next
  // turn; a text that only moves, as when it is scrolled, is not.

  struct UIKitTextInteractionOverlay: UIViewRepresentable {
    let model: TextSelectionModel
    let coordinator: TextSelectionCoordinator?
    let layoutCollection: any TextLayoutCollection
    /// The times the layouts were read once more; a new count brings the answer to that reading.
    let settledReadingCount: Int
    let readLayoutsOnceMore: @MainActor () -> Void

    final class Coordinator {
      var answeredReadingCount = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextInteractionView {
      context.coordinator.answeredReadingCount = settledReadingCount
      updateModel()
      let view = UITextInteractionView(model: model, openURL: context.environment.openURL)
      view.linkHoverAction = context.environment.textLinkHoverAction
      view.linkInteractions = context.environment.textLinkInteractions
      view.copiedLinkResolver = context.environment.textCopiedLinkResolver
      return view
    }

    func updateUIView(_ uiView: UITextInteractionView, context: Context) {
      if settledReadingCount != context.coordinator.answeredReadingCount {
        context.coordinator.answeredReadingCount = settledReadingCount
      } else if model.isLaidOutDifferently(in: layoutCollection) {
        // State must not change during a view update.
        Task { @MainActor in readLayoutsOnceMore() }
      }
      updateModel()
      uiView.model = model
      uiView.openURL = context.environment.openURL
      uiView.linkHoverAction = context.environment.textLinkHoverAction
      uiView.linkInteractions = context.environment.textLinkInteractions
      uiView.copiedLinkResolver = context.environment.textCopiedLinkResolver
    }

    private func updateModel() {
      model.setCoordinator(coordinator)
      model.setLayoutCollection(layoutCollection)
    }
  }
#endif
