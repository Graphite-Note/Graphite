import Foundation

/// A ``MarkupParser`` implementation backed by Foundation’s Markdown support.
///
/// This parser leverages Foundation’s Markdown support and preserves structure via
/// presentation intents.
///
/// This parser can process its output to expand custom emoji and math expressions into
/// inline attachments.
public struct AttributedStringMarkdownParser: MarkupParser {
  private let baseURL: URL?
  private let options: AttributedString.MarkdownParsingOptions
  private let processor: PatternProcessor
  private let marksBlockStartLines: Bool

  /// - Parameter marksBlockStartLines: Graphite patch 41: marks each top-level block with the
  ///   source line it starts at (``TextBlockStartLineAttribute``).
  public init(
    baseURL: URL?,
    options: AttributedString.MarkdownParsingOptions = .init(),
    syntaxExtensions: [SyntaxExtension] = [],
    marksBlockStartLines: Bool = false
  ) {
    self.baseURL = baseURL
    self.options = options
    self.processor = PatternProcessor(syntaxExtensions: syntaxExtensions)
    self.marksBlockStartLines = marksBlockStartLines
  }

  public func attributedString(for input: String) throws -> AttributedString {
    var parsingOptions = options
    if marksBlockStartLines { parsingOptions.appliesSourcePositionAttributes = true }
    var parsed = try AttributedString(
      markdown: input,
      including: \.textual,
      options: parsingOptions,
      baseURL: baseURL
    )
    // The positions are removed before the syntax extensions run: they split a paragraph's
    // text into a run per line, and the extensions read one run at a time.
    if marksBlockStartLines { parsed.markBlockStartLines() }
    return try processor.expand(parsed)
  }
}

extension MarkupParser where Self == AttributedStringMarkdownParser {
  /// Creates a Markdown parser configured for inline-only syntax.
  public static func inlineMarkdown(
    baseURL: URL? = nil,
    syntaxExtensions: [AttributedStringMarkdownParser.SyntaxExtension] = []
  ) -> Self {
    .init(
      baseURL: baseURL,
      options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace),
      syntaxExtensions: syntaxExtensions
    )
  }

  /// Creates a Markdown parser configured for full-document syntax.
  public static func markdown(
    baseURL: URL? = nil,
    syntaxExtensions: [AttributedStringMarkdownParser.SyntaxExtension] = []
  ) -> Self {
    .init(
      baseURL: baseURL,
      syntaxExtensions: syntaxExtensions
    )
  }
}
