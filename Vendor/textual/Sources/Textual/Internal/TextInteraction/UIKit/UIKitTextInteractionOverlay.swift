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

  struct UIKitTextInteractionOverlay: UIViewRepresentable {
    let model: TextSelectionModel
    let coordinator: TextSelectionCoordinator?
    let layoutCollection: any TextLayoutCollection

    func makeUIView(context: Context) -> UITextInteractionView {
      updateModel()
      let view = UITextInteractionView(model: model, openURL: context.environment.openURL)
      view.linkHoverAction = context.environment.textLinkHoverAction
      view.linkInteractions = context.environment.textLinkInteractions
      return view
    }

    func updateUIView(_ uiView: UITextInteractionView, context: Context) {
      updateModel()
      uiView.model = model
      uiView.openURL = context.environment.openURL
      uiView.linkHoverAction = context.environment.textLinkHoverAction
      uiView.linkInteractions = context.environment.textLinkInteractions
    }

    private func updateModel() {
      model.setCoordinator(coordinator)
      model.setLayoutCollection(layoutCollection)
    }
  }
#endif
