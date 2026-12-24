import SwiftUI

extension StructuredText {
  struct UnorderedList: View {
    @Environment(\.listItemSpacing) private var listItemSpacing
    @Environment(\.textEnvironment) private var textEnvironment

    private let intent: PresentationIntent.IntentType?
    private let content: AttributedSubstring
    /// Graphite patch 64: the direction the list runs in; nil where none is decided.
    private let direction: LayoutDirection?

    init(intent: PresentationIntent.IntentType?, content: AttributedSubstring, direction: LayoutDirection?) {
      self.intent = intent
      self.content = content
      self.direction = direction
    }

    var body: some View {
      let runs = content.blockRuns(parent: intent)

      BlockVStack(minimumWidth: content.minimumWidth(ofList: intent, in: textEnvironment)) {
        ForEach(runs.indices, id: \.self) { index in
          let run = runs[index]
          let itemDirection = direction.map { direction in content[run.range].directionOfFirstLetter ?? direction }

          UnorderedListItem(
            intent: run.intent,
            content: content[run.range],
            direction: itemDirection
          )
          .blockDirection(itemDirection, inside: direction)
        }
      }
      .environment(\.resolvedListItemSpacing, listItemSpacing.resolve(in: textEnvironment))
      .environment(\.listItemSpacingEnabled, true)
    }
  }
}

extension StructuredText {
  fileprivate struct UnorderedListItem: View {
    @Environment(\.listItemStyle) private var listItemStyle
    @Environment(\.unorderedListMarker) private var unorderedListMarker

    private let intent: PresentationIntent.IntentType?
    private let content: AttributedSubstring
    /// Graphite patch 64: the direction the item runs in; nil where none is decided.
    private let direction: LayoutDirection?

    init(
      intent: PresentationIntent.IntentType?,
      content: AttributedSubstring,
      direction: LayoutDirection?
    ) {
      self.intent = intent
      self.content = content
      self.direction = direction
    }

    var body: some View {
      // Graphite patch: the item's blocks are read as subviews, whose spacing the item passes
      // on to the list, and the list to the block stack around it (patch 36).
      Group(subviews: BlockContent(parent: intent, content: content, containerDirection: direction)) { blocks in
        let configuration = ListItemStyleConfiguration(
          marker: .init(marker),
          block: .init(blocks),
          indentationLevel: indentationLevel,
          content: content
        )
        let resolvedStyle = listItemStyle.resolve(configuration: configuration)

        AnyView(resolvedStyle)
          .containerValue(\.textualContainedBlockSpacing, StructuredText.blockSpacing(of: blocks))
      }
    }

    private var marker: some View {
      AnyView(
        unorderedListMarker.resolve(
          configuration: .init(
            indentationLevel: indentationLevel
          )
        )
      )
    }

    private var indentationLevel: Int {
      content.runs.first?.presentationIntent?.indentationLevel ?? 0
    }
  }
}
