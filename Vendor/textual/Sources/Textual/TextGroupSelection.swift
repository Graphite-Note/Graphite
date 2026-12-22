import SwiftUI

// MARK: - Overview
//
// Graphite addition: several structured texts that Select All takes as one.
//
// Each `StructuredText` has a selection of its own, which ends at its edges. A host that shows a document as many texts,
// some of them made only as they are scrolled to, says so with `textual.selectsAllTexts(copying:)`. Select All in one of
// them then selects them all, those not made yet too, and a copy asks the host for the whole text. The texts of a group
// share one `TextSelectionCoordinator`, so a new selection in one of them ends any other.
//
// iOS offers no Select All for these texts (`UITextInteractionView`), so there the modifiers do nothing.

/// What a copy puts on the pasteboard.
public struct CopiedText: Hashable, Sendable {
  public let plainText: String
  public let html: String

  public init(plainText: String, html: String) {
    self.plainText = plainText
    self.html = html
  }

  /// What selecting the whole of a ``StructuredText`` of `markup` and copying it writes.
  @MainActor public init(
    markup: String,
    parser: any MarkupParser,
    copiedLinks: TextCopiedLink.Resolver? = nil
  ) throws {
    let formatter = Formatter(try parser.attributedString(for: markup), copiedLink: copiedLinks)
    self.init(plainText: formatter.plainText(), html: formatter.html())
  }
}

extension TextualNamespace where Base: View {
  /// Graphite addition: makes Select All in one selectable text of this view select them all.
  ///
  /// - Parameter copying: The text of the whole group, asked for when it is copied. Every text drawn as selected should be
  ///   in it; leave the others out with ``excludedFromSelectAll()``.
  @MainActor public func selectsAllTexts(copying: @escaping @MainActor () async -> CopiedText) -> some View {
    #if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(AppKit) && !targetEnvironment(macCatalyst)
      base.modifier(TextGroupSelection(copying: copying))
    #else
      base
    #endif
  }

  /// Graphite addition: leaves the texts of this view out of the group they are in.
  @MainActor public func excludedFromSelectAll() -> some View {
    #if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(AppKit) && !targetEnvironment(macCatalyst)
      base.environment(\.textGroupCoordinator, nil)
    #else
      base
    #endif
  }

  /// Graphite addition: draws a view that is no structured text, but whose text the group's copy has, as selected while
  /// the whole group is: as a picture among selected text.
  @MainActor public func selectedWithAllTexts() -> some View {
    #if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(AppKit) && !targetEnvironment(macCatalyst)
      base.modifier(SelectedWithTextGroup())
    #else
      base
    #endif
  }
}

#if TEXTUAL_ENABLE_TEXT_SELECTION
  extension EnvironmentValues {
    /// The coordinator of the group of texts a view is in; nil gives each text one of its own.
    @Entry var textGroupCoordinator: TextSelectionCoordinator? = nil
  }
#endif
