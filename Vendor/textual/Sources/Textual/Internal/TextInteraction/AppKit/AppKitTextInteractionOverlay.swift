#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(AppKit) && !targetEnvironment(macCatalyst)
  import SwiftUI

  // MARK: - Overview
  //
  // `AppKitTextInteractionOverlay` bridges the shared `TextSelectionModel` into an `NSView`.
  //
  // The view reads the model's exclusion rectangles for hit-testing. This allows embedded scrollable regions (like
  // code blocks) to receive touch events while the parent handles text selection. The view also
  // manages selection gestures, keyboard-driven updates, and context menus while SwiftUI renders
  // the text.

  struct AppKitTextInteractionOverlay: NSViewRepresentable {
    let model: TextSelectionModel
    let coordinator: TextSelectionCoordinator?
    /// What the text shows; SwiftUI updates this view when it changes, and the layouts are read again once the text is at rest.
    let contentMark: AnyHashable

    func makeNSView(context: Context) -> NSTextInteractionView {
      model.setCoordinator(coordinator)
      let view = NSTextInteractionView(model: model, openURL: context.environment.openURL)
      view.contentMark = contentMark
      view.linkHoverAction = context.environment.textLinkHoverAction
      view.linkInteractions = context.environment.textLinkInteractions
      view.selectionMenu = context.environment.textSelectionMenu
      view.copiedLinkResolver = context.environment.textCopiedLinkResolver
      return view
    }

    func updateNSView(_ nsView: NSTextInteractionView, context: Context) {
      model.setCoordinator(coordinator)
      if nsView.contentMark != contentMark { // SwiftUI also updates the view as it appears, with the first reading running
        nsView.contentMark = contentMark
        model.readLayoutsOnceAtRest()
      }
      nsView.model = model
      nsView.openURL = context.environment.openURL
      nsView.linkHoverAction = context.environment.textLinkHoverAction
      nsView.linkInteractions = context.environment.textLinkInteractions
      nsView.selectionMenu = context.environment.textSelectionMenu
      nsView.copiedLinkResolver = context.environment.textCopiedLinkResolver
    }
  }
#endif
