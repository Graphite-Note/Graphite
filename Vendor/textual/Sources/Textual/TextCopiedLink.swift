import SwiftUI

/// Graphite addition: what a copy or a share of selectable ``StructuredText`` writes for a link. A host draws some
/// links with addresses only it follows (a note of its library, a footnote's number, a picture's zoom), which mean
/// nothing in another app.
public enum TextCopiedLink: Equatable, Sendable {
  /// The link's text, linked to this address.
  case address(URL)
  /// The link's text; the HTML names the note of the host's library it goes to, as Obsidian's does, without an
  /// address, so only an app that reads the name makes a link of it.
  case note(target: String)
  /// The link's text, picture or formula, linked to nothing.
  case unlinked
  /// Another text than the one shown, linked to nothing.
  case text(String)

  /// What a copied link is for a link's address.
  public typealias Resolver = @Sendable (URL) -> TextCopiedLink
}

extension EnvironmentValues {
  /// Nil unless a host asks: every link is copied with its address.
  @Entry var textCopiedLinkResolver: TextCopiedLink.Resolver? = nil
}

extension TextualNamespace where Base: View {
  /// Graphite addition: says what a copy or a share of selectable text writes for its links.
  public func copiedLinks(_ resolver: TextCopiedLink.Resolver?) -> some View {
    base.environment(\.textCopiedLinkResolver, resolver)
  }
}
