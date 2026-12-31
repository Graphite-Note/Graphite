import SwiftUI

/// Graphite patch 41: the source line the innermost block of parsed Markdown a run is in (a
/// paragraph, a list item's paragraph, a heading, a code block) starts at, 1 for the text's first
/// line. `AttributedStringMarkdownParser` sets it when asked to (`marksBlockStartLines`), from the
/// positions Foundation's parser gives each run, which it then removes, so the runs a text is
/// drawn from stay as they were. A block of blocks starts at its first block's line.
public enum TextBlockStartLineAttribute: AttributedStringKey {
  public typealias Value = Int
  public static let name = "Textual.BlockStartLine"
}

/// Graphite patch 41: where each block of a ``StructuredText`` is drawn, a list and each of its
/// items included, told to a host by the line the block starts at (``TextBlockStartLineAttribute``)
/// and the block's identity, as a list and its first item start at the same line: a host that
/// keeps a paragraph of the text still on screen measures it with this. The frame is in the named
/// coordinate space `coordinateSpaceName`, which the host sets around the text, nil when the
/// block goes away, and where its first line's baseline is in that space. Two receivers with the
/// same `identifier` are the same, so a host that makes a new one at each update does not update
/// the text.
public struct TextBlockFrameReceiver: Equatable, Sendable {
  public let identifier: String
  public let coordinateSpaceName: String
  private let report: @MainActor @Sendable (_ startLine: Int, _ blockIdentity: Int, _ change: TextBlockGeometryChange) -> Void

  public init(identifier: String, coordinateSpaceName: String,
              report: @escaping @MainActor @Sendable (_ startLine: Int, _ blockIdentity: Int, _ change: TextBlockGeometryChange) -> Void) {
    self.identifier = identifier
    self.coordinateSpaceName = coordinateSpaceName
    self.report = report
  }

  @MainActor func callAsFunction(_ startLine: Int, _ blockIdentity: Int, _ change: TextBlockGeometryChange) {
    report(startLine, blockIdentity, change)
  }

  public static func == (first: TextBlockFrameReceiver, second: TextBlockFrameReceiver) -> Bool {
    first.identifier == second.identifier && first.coordinateSpaceName == second.coordinateSpaceName
  }
}

/// Graphite patch 41: what a ``TextBlockFrameReceiver`` is told of a block.
public enum TextBlockGeometryChange: Equatable, Sendable {
  /// The block's frame, nil when the block went away, and whether the block draws lines of text: a paragraph, a
  /// heading, a list or a quote, rather than a code block, a table or a rule.
  case frame(CGRect?, drawsLinesOfText: Bool)
  /// The y of the block's first baseline.
  case firstBaseline(CGFloat)
}

extension EnvironmentValues {
  /// Nil unless a host asks: then no block reports its frame.
  @Entry public var textBlockFrameReceiver: TextBlockFrameReceiver? = nil
}

extension TextualNamespace where Base: View {
  /// Graphite patch 41: tells `receiver` where each block of the text is drawn.
  public func blockFrameReceiver(_ receiver: TextBlockFrameReceiver?) -> some View {
    base.environment(\.textBlockFrameReceiver, receiver)
  }
}

extension AttributedString {
  /// Marks each run with the first source line of the innermost block it is in, and removes the
  /// runs' source positions.
  mutating func markBlockStartLines() {
    var startLines: [Int: Int] = [:]
    var marks: [(Range<AttributedString.Index>, Int)] = []
    for run in runs {
      guard let identity = run.presentationIntent?.components.first?.identity else { continue }
      if let line = run.markdownSourcePosition?.startLine { startLines[identity] = min(startLines[identity] ?? line, line) }
      marks.append((run.range, identity))
    }
    for (range, identity) in marks {
      if let startLine = startLines[identity] { self[range][TextBlockStartLineAttribute.self] = startLine }
    }
    self.markdownSourcePosition = nil
  }
}

extension StructuredText {
  /// Reports a top-level block's frame to the environment's receiver, when there is one.
  struct BlockFrameReporter: ViewModifier {
    let block: AttributedSubstring
    let intent: PresentationIntent.IntentType?
    @Environment(\.textBlockFrameReceiver) private var receiver

    /// A code block, a table and a rule are drawn in their own way, at another size than as lines of text.
    private var drawsLinesOfText: Bool {
      switch intent?.kind {
      case .codeBlock, .table, .tableHeaderRow, .tableRow, .tableCell, .thematicBreak: false
      default: true
      }
    }

    func body(content: Content) -> some View {
      if let receiver, let identity = intent?.identity, let startLine = block.blockStartLine {
        content
          // Graphite patch 72: read behind the block, not on it. `onGeometryChange` hides the container values of the view it
          // is on, so the block stack knew the block's spacing only in a second pass (patch 36).
          .background {
            Color.clear.onGeometryChange(for: CGRect.self) { geometry in
              geometry.frame(in: .named(receiver.coordinateSpaceName))
            } action: { frame in
              receiver(startLine, identity, .frame(frame, drawsLinesOfText: drawsLinesOfText))
            }
          }
          // A view of no size standing on the block's first baseline.
          .background(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
            Color.clear.frame(width: 0, height: 0)
              .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.frame(in: .named(receiver.coordinateSpaceName)).minY
              } action: { baseline in
                receiver(startLine, identity, .firstBaseline(baseline))
              }
          }
          .onDisappear { receiver(startLine, identity, .frame(nil, drawsLinesOfText: drawsLinesOfText)) }
      } else {
        content
      }
    }
  }
}

extension AttributedSubstring {
  /// The source line the block starts at, as `markBlockStartLines()` marked it.
  var blockStartLine: Int? {
    runs.lazy.compactMap { run in run[TextBlockStartLineAttribute.self] }.first
  }
}
