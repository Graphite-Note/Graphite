import SwiftUI

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

#if canImport(UIKit) || canImport(AppKit)
  /// Graphite addition: a selection of ``StructuredText`` with the text around it, as a host is told of it.
  public struct TextSelectionInText {
    /// The text shown before the selection, in the same selectable text.
    public let before: String
    public let selected: String
    public let after: String
    /// Ends the selection, as after a host's item that changed how the text looks.
    public let endSelection: @MainActor () -> Void
  }

  /// Graphite addition: the items a host adds to the menu of selected ``StructuredText``.
  public struct TextSelectionMenu {
    #if canImport(UIKit)
      public typealias Item = UIMenuElement
    #else
      public typealias Item = NSMenuItem
    #endif

    /// The items for a selection, asked for as the menu opens; empty for one the host has nothing for.
    public let items: @MainActor (TextSelectionInText) -> [Item]

    public init(items: @escaping @MainActor (TextSelectionInText) -> [Item]) {
      self.items = items
    }
  }

  extension EnvironmentValues {
    /// Nil unless a host asks: the menu then has only the text's own items.
    @Entry var textSelectionMenu: TextSelectionMenu? = nil
  }

  extension TextualNamespace where Base: View {
    /// Graphite addition: adds a host's own items to the menu of selected text.
    public func selectionMenu(_ menu: TextSelectionMenu?) -> some View {
      base.environment(\.textSelectionMenu, menu)
    }
  }
#endif

#if TEXTUAL_ENABLE_TEXT_SELECTION
  extension TextSelectionModel {
    /// The selection as a host is told of it; nil while nothing is selected.
    @MainActor func selectionInText() -> TextSelectionInText? {
      guard let selectedRange, !selectedRange.isCollapsed else { return nil }
      return TextSelectionInText(
        before: text(in: TextRange(start: startPosition, end: selectedRange.start)),
        selected: text(in: selectedRange),
        after: text(in: TextRange(start: selectedRange.end, end: endPosition)),
        endSelection: { [weak self] in self?.selectedRange = nil }
      )
    }
  }
#endif
