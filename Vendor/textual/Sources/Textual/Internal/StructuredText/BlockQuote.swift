import SwiftUI

extension StructuredText {
  struct BlockQuote: View {
    @Environment(\.blockQuoteStyle) private var blockQuoteStyle

    private let intent: PresentationIntent.IntentType?
    private let content: AttributedSubstring
    /// Graphite patch 64: the direction the quote runs in; nil where none is decided.
    private let direction: LayoutDirection?

    init(intent: PresentationIntent.IntentType?, content: AttributedSubstring, direction: LayoutDirection?) {
      self.intent = intent
      self.content = content
      self.direction = direction
    }

    var body: some View {
      // Graphite patch: the quote's blocks are read as subviews, whose spacing the quote
      // passes on to the block stack around it (patch 36); the style holds them in its views.
      Group(subviews: BlockContent(parent: intent, content: content, containerDirection: direction)) { blocks in
        let configuration = BlockStyleConfiguration(
          label: .init(blocks),
          indentationLevel: indentationLevel
        )
        let resolvedStyle = blockQuoteStyle.resolve(configuration: configuration)

        AnyView(resolvedStyle)
          .containerValue(\.textualContainedBlockSpacing, StructuredText.blockSpacing(of: blocks))
      }
    }

    private var indentationLevel: Int {
      content.runs.first?.presentationIntent?.indentationLevel ?? 0
    }
  }
}
