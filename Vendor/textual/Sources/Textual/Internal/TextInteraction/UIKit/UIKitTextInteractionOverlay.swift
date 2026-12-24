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
  // Graphite patch 45: `TextLayoutReader` hands the text's layouts to the model, not this view, as it
  // did (patches 42 and 43): its update then ran in every frame the text moved in.

  struct UIKitTextInteractionOverlay: UIViewRepresentable {
    let model: TextSelectionModel
    let coordinator: TextSelectionCoordinator?
    /// What the text shows; SwiftUI updates this view when it changes, and the layouts are read again.
    let contentMark: AnyHashable

    func makeUIView(context: Context) -> UITextInteractionView {
      model.setCoordinator(coordinator)
      let view = UITextInteractionView(model: model, openURL: context.environment.openURL)
      view.linkHoverAction = context.environment.textLinkHoverAction
      view.linkInteractions = context.environment.textLinkInteractions
      view.selectionMenu = context.environment.textSelectionMenu
      view.copiedLinkResolver = context.environment.textCopiedLinkResolver
      return view
    }

    func updateUIView(_ uiView: UITextInteractionView, context: Context) {
      model.setCoordinator(coordinator)
      model.readLayoutsAgain()
      uiView.model = model
      uiView.openURL = context.environment.openURL
      uiView.linkHoverAction = context.environment.textLinkHoverAction
      uiView.linkInteractions = context.environment.textLinkInteractions
      uiView.selectionMenu = context.environment.textSelectionMenu
      uiView.copiedLinkResolver = context.environment.textCopiedLinkResolver
    }
  }
#endif
