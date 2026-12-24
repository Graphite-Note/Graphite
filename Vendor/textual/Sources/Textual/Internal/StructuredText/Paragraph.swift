import SwiftUI

extension StructuredText {
  struct Paragraph: View {
    @Environment(\.paragraphStyle) private var paragraphStyle

    private let content: AttributedSubstring
    /// Graphite patch 64: the direction the paragraph runs in; nil where none is decided.
    private let direction: LayoutDirection?

    init(_ content: AttributedSubstring, direction: LayoutDirection?) {
      self.content = content
      self.direction = direction
    }

    var body: some View {
      let configuration = BlockStyleConfiguration(
        label: .init(label),
        indentationLevel: indentationLevel
      )
      let resolvedStyle = paragraphStyle.resolve(configuration: configuration)

      AnyView(resolvedStyle)
    }

    private var label: some View {
      WithInlineStyle(shownContent) { styled in
        // Graphite patch: a paragraph marked with `TruncatedLinesAttribute` draws each line on one
        // line of its own (patch 38).
        if TruncatedLines.isMarked(styled) {
          TruncatedLines(content: styled)
        } else {
          TextFragment(styled)
        }
      }
    }

    /// Graphite patch 64: a line of the paragraph may run the other way.
    private var shownContent: AttributedString {
      let text = AttributedString(content)
      return direction.map(text.linesOnTheirOwnSides(in:)) ?? text
    }

    private var indentationLevel: Int {
      content.presentationIntent?.indentationLevel ?? 0
    }
  }
}
