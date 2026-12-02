import Foundation

/// Graphite patch 39: draws a run in the font of the text around it scaled by a factor, as
/// HTML's `<small>` or `<span style="font-size: 80%">` draws its text. A host attaches it to an
/// `AttributedString` run; `WithInlineStyle` scales the run's font (or the environment's) before
/// it applies the inline style, so code or bold text in the run keeps its own look at the
/// smaller size. A host's parser does not know the font a block of text is drawn in (a heading,
/// a table cell), so it cannot set an absolute size.
public enum FontScaleAttribute: AttributedStringKey {
  public typealias Value = CGFloat
  public static let name = "Textual.FontScale"
}
