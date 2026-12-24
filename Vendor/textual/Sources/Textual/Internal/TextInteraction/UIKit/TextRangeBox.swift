#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
  import UIKit

  final class TextRangeBox: UITextRange {
    private let _start: TextPositionBox
    private let _end: TextPositionBox

    override var start: UITextPosition { _start }
    override var end: UITextPosition { _end }

    override var isEmpty: Bool {
      _start.held == _end.held
    }

    init(_ range: TextRange, in model: TextSelectionModel) {
      _start = TextPositionBox(range.start, in: model)
      _end = TextPositionBox(range.end, in: model)
    }

    /// Graphite patch 67: the range in the text as it is laid out now.
    func range(in model: TextSelectionModel) -> TextRange {
      TextRange(from: _start.position(in: model), to: _end.position(in: model))
    }
  }
#endif
