#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit

  // MARK: - Overview
  //
  // Graphite addition: the keys that scroll, while a text of the document has the keyboard.
  //
  // SwiftUI's scroll view answers none of AppKit's scrolling commands, and it gets no key a text was given. After a click
  // in a text, the arrows, Space, Page Up and Page Down, Home and End did nothing but sound an alert.

  enum AppKitKeyboardScrolling: Equatable {
    case lines(CGFloat)
    case pages(CGFloat)
    case toTop
    case toBottom

    /// About what a browser scrolls for an arrow, and keeps of a page in sight.
    private static let lineHeight: CGFloat = 40

    init?(command: Selector) {
      switch command {
      case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.scrollLineUp(_:)): self = .lines(-1)
      case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.scrollLineDown(_:)): self = .lines(1)
      case #selector(NSResponder.pageUp(_:)), #selector(NSResponder.scrollPageUp(_:)): self = .pages(-1)
      case #selector(NSResponder.pageDown(_:)), #selector(NSResponder.scrollPageDown(_:)): self = .pages(1)
      case #selector(NSResponder.moveToBeginningOfDocument(_:)), #selector(NSResponder.scrollToBeginningOfDocument(_:)):
        self = .toTop
      case #selector(NSResponder.moveToEndOfDocument(_:)), #selector(NSResponder.scrollToEndOfDocument(_:)): self = .toBottom
      default: return nil
      }
    }

    /// Space, and Space with Shift, which AppKit takes for typing.
    init?(typed event: NSEvent) {
      let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
      guard event.charactersIgnoringModifiers == " ", modifiers.isEmpty || modifiers == .shift else { return nil }
      self = .pages(modifiers == .shift ? -1 : 1)
    }

    /// Scrolls the nearest scroll view around `view` with more above or below; false when there is none. At its end
    /// already, nothing moves.
    @MainActor func scroll(around view: NSView) -> Bool {
      var ancestor = view.superview
      while let current = ancestor {
        if let scrollView = current as? NSScrollView, scroll(scrollView) { return true }
        ancestor = current.superview
      }
      return false
    }

    /// The document is flipped, as SwiftUI's and a text view's are: down is more.
    @MainActor private func scroll(_ scrollView: NSScrollView) -> Bool {
      let clipView = scrollView.contentView
      let visibleHeight = clipView.bounds.height - scrollView.contentInsets.top - scrollView.contentInsets.bottom
      guard let documentView = scrollView.documentView, documentView.isFlipped, documentView.frame.height > visibleHeight + 1 else {
        return false
      }
      var target = clipView.bounds
      switch self {
      case .lines(let count): target.origin.y += count * Self.lineHeight
      case .pages(let count): target.origin.y += count * max(visibleHeight - Self.lineHeight, Self.lineHeight)
      case .toTop: target.origin.y = -scrollView.contentInsets.top
      case .toBottom: target.origin.y = documentView.frame.height
      }
      clipView.scroll(to: clipView.constrainBoundsRect(target).origin)
      scrollView.reflectScrolledClipView(clipView)
      return true
    }
  }
#endif
