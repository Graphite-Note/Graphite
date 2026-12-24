import SwiftUI

extension StructuredText {
  struct BlockContent<Content: AttributedStringProtocol>: View {
    private let parent: PresentationIntent.IntentType?
    let content: Content
    /// Graphite patch 64: the direction of the block these blocks are in, where each takes its own; nil where no
    /// block is given one.
    let containerDirection: LayoutDirection?

    init(parent: PresentationIntent.IntentType? = nil, content: Content, containerDirection: LayoutDirection?) {
      self.parent = parent
      self.content = content
      self.containerDirection = containerDirection
    }

    var body: some View {
      let runs = content.blockRuns(parent: parent)

      // Graphite patch: one block is shown without the stack, whose layout and spacing
      // preferences place a block only beside another; a single heading or paragraph, as
      // most of the reading view's texts are, made them for nothing.
      // Graphite patch 41: each block tells a host that asks where it is drawn.
      if runs.count == 1, let run = runs.first {
        block(run)
      } else {
        BlockVStack {
          ForEach(runs.indices, id: \.self) { index in
            block(runs[index])
          }
        }
      }
    }

    private func block(_ run: AttributedString.BlockRuns.BlockRun) -> some View {
      let direction = direction(of: run)
      return Block(intent: run.intent, content: content[run.range], direction: direction)
        .blockDirection(direction, inside: containerDirection, fillsWidth: !run.keepsItsWidth(in: content))
        .modifier(BlockFrameReporter(block: content[run.range], intent: run.intent))
    }
  }
}

extension StructuredText {
  struct Block: View {
    private let intent: PresentationIntent.IntentType?
    private let content: AttributedSubstring
    /// Graphite patch 64: the direction the block runs in; nil where none is decided.
    private let direction: LayoutDirection?

    init(intent: PresentationIntent.IntentType?, content: AttributedSubstring, direction: LayoutDirection?) {
      self.intent = intent
      self.content = content
      self.direction = direction
    }

    var body: some View {
      switch intent?.kind {
      case .paragraph where content.isMathBlock:
        MathBlock(content)
      case .paragraph:
        Paragraph(content, direction: direction)
      case .header(let level):
        Heading(content, level: level)
      case .orderedList:
        OrderedList(intent: intent, content: content, direction: direction)
      case .unorderedList:
        UnorderedList(intent: intent, content: content, direction: direction)
      case .codeBlock(let languageHint) where languageHint?.lowercased() == "math":
        MathCodeBlock(content)
      case .codeBlock(let languageHint):
        CodeBlock(content, languageHint: languageHint)
      case .blockQuote:
        BlockQuote(intent: intent, content: content, direction: direction)
      case .thematicBreak:
        ThematicBreak(content)
      case .table(let columns):
        Table(intent: intent, content: content, columns: columns, direction: direction)
      default:
        Paragraph(content, direction: direction)
      }
    }
  }
}
